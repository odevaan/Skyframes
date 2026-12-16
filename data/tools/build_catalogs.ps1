param(
    [double]$MaxStarMag = 7.0,
    [double]$MaxDsoMag = 11.5,
    [double]$MinDsoMajAxArcmin = 10.0,
    [switch]$IncludeAllDSOs,
    [switch]$ForceDownload
)

$ErrorActionPreference = "Stop"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$DataDir = Split-Path -Parent $ScriptDir
$RawDir = Join-Path $DataDir "raw"
$OutDir = Join-Path $DataDir "catalogs"
$ExtraDir = Join-Path $OutDir "extra"

New-Item -ItemType Directory -Force -Path $RawDir, $OutDir, $ExtraDir | Out-Null
# Prevent Godot from trying to import raw astronomical CSVs as i18n translations
if (-not (Test-Path (Join-Path $RawDir ".gdignore"))) {
    Set-Content -Path (Join-Path $RawDir ".gdignore") -Value "" -Encoding UTF8
}

function Get-RawFile {
    param([string]$Url, [string]$OutFile)
    if ($ForceDownload -or -not (Test-Path $OutFile) -or (Get-Item $OutFile).Length -lt 100) {
        Write-Host "Downloading $Url ..."
        & curl.exe -sSL --fail -o $OutFile $Url
        if ($LASTEXITCODE -ne 0) {
            throw "Failed to download $Url"
        }
    } else {
        Write-Host "Using cached $OutFile"
    }
}

$ngcCsv = Join-Path $RawDir "NGC.csv"
$addCsv = Join-Path $RawDir "addendum.csv"
$hygCsv = Join-Path $RawDir "hygdata_v41.csv"
$conLinesJson = Join-Path $RawDir "constellations.lines.json"
$conMetaJson = Join-Path $RawDir "constellations.json"

Get-RawFile "https://raw.githubusercontent.com/mattiaverga/OpenNGC/master/database_files/NGC.csv" $ngcCsv
Get-RawFile "https://raw.githubusercontent.com/mattiaverga/OpenNGC/master/database_files/addendum.csv" $addCsv
Get-RawFile "https://raw.githubusercontent.com/astronexus/HYG-Database/main/hyg/CURRENT/hygdata_v41.csv" $hygCsv
Get-RawFile "https://raw.githubusercontent.com/ofrohn/d3-celestial/master/data/constellations.lines.json" $conLinesJson
Get-RawFile "https://raw.githubusercontent.com/ofrohn/d3-celestial/master/data/constellations.json" $conMetaJson

function Parse-HmsToDeg {
    param([string]$S)
    if ([string]::IsNullOrWhiteSpace($S)) { return $null }
    $parts = $S.Trim().Split(':')
    if ($parts.Count -lt 2) { return $null }
    $h = [double]$parts[0]
    $m = [double]$parts[1]
    $sec = if ($parts.Count -ge 3) { [double]$parts[2] } else { 0.0 }
    return ($h + $m / 60.0 + $sec / 3600.0) * 15.0
}

function Parse-DmsToDeg {
    param([string]$S)
    if ([string]::IsNullOrWhiteSpace($S)) { return $null }
    $t = $S.Trim()
    $sign = 1.0
    if ($t.StartsWith("-")) { $sign = -1.0; $t = $t.Substring(1) }
    elseif ($t.StartsWith("+")) { $t = $t.Substring(1) }
    $parts = $t.Split(':')
    if ($parts.Count -lt 2) { return $null }
    $d = [double]$parts[0]
    $m = [double]$parts[1]
    $sec = if ($parts.Count -ge 3) { [double]$parts[2] } else { 0.0 }
    return $sign * ($d + $m / 60.0 + $sec / 3600.0)
}

function Parse-DoubleOrNull {
    param([string]$S)
    if ([string]::IsNullOrWhiteSpace($S)) { return $null }
    $out = 0.0
    if ([double]::TryParse($S.Trim(), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$out)) {
        return $out
    }
    return $null
}

# 1. Build Stars starter catalog from HYG v4.1
Write-Host "Building stars_starter.json (mag <= $MaxStarMag)..."
$stars = [System.Collections.Generic.List[object]]::new()
$reader = [System.IO.StreamReader]::new($hygCsv)
try {
    $headerLine = $reader.ReadLine()
    $headers = $headerLine.Split(',') | ForEach-Object { $_.Trim('"') }
    $idx = @{}
    for ($i = 0; $i -lt $headers.Count; $i++) { $idx[$headers[$i]] = $i }

    $iId = $idx["id"]
    $iHip = $idx["hip"]
    $iProper = $idx["proper"]
    $iBf = $idx["bf"]
    $iRa = $idx["ra"]
    $iDec = $idx["dec"]
    $iMag = $idx["mag"]
    $iCi = $idx["ci"]
    $iCon = $idx["con"]
    $iSpect = $idx["spect"]

    while (-not $reader.EndOfStream) {
        $line = $reader.ReadLine()
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        # HYG fields are simple CSV (no embedded commas in numeric/name fields we need; strip quotes)
        $cols = $line.Split(',')
        if ($cols.Count -le $iCi) { continue }
        $magVal = Parse-DoubleOrNull ($cols[$iMag].Trim('"'))
        if ($null -eq $magVal -or $magVal -gt $MaxStarMag) { continue }
        # Skip the Sun (id=0 or mag < -20)
        if ($magVal -lt -10.0) { continue }
        $raHr = Parse-DoubleOrNull ($cols[$iRa].Trim('"'))
        $decDeg = Parse-DoubleOrNull ($cols[$iDec].Trim('"'))
        if ($null -eq $raHr -or $null -eq $decDeg) { continue }
        $ciVal = Parse-DoubleOrNull ($cols[$iCi].Trim('"'))
        if ($null -eq $ciVal) { $ciVal = 0.45 }
        $proper = $cols[$iProper].Trim('"').Trim()
        $bf = $cols[$iBf].Trim('"').Trim()
        $con = $cols[$iCon].Trim('"').Trim()
        $hip = $cols[$iHip].Trim('"').Trim()
        $name = if ($proper) { $proper } elseif ($bf) { $bf } elseif ($hip) { "HIP $hip" } else { "" }

        # Compact array format for ultra-fast loading: [ra_deg, dec_deg, mag, bv, name, con]
        $stars.Add(@(
            [math]::Round($raHr * 15.0, 5),
            [math]::Round($decDeg, 5),
            [math]::Round($magVal, 2),
            [math]::Round($ciVal, 2),
            $name,
            $con
        ))
    }
} finally {
    $reader.Close()
}

$starsPayload = [ordered]@{
    format = "skyframes_stars_v1"
    source = "HYG Database v4.1 (CC BY-SA 4.0)"
    epoch = "J2000"
    max_mag = $MaxStarMag
    columns = @("ra_deg", "dec_deg", "mag", "bv", "name", "constellation")
    count = $stars.Count
    stars = $stars
}
$starsOut = Join-Path $OutDir "stars_starter.json"
$starsPayload | ConvertTo-Json -Depth 4 -Compress | Set-Content -Path $starsOut -Encoding UTF8
Write-Host "  Wrote $($stars.Count) stars to $starsOut"

# 2. Build DSO starter catalog from OpenNGC (NGC.csv + addendum.csv)
Write-Host "Building dso_starter.json..."
$dsoList = [System.Collections.Generic.List[object]]::new()
$seenIds = [System.Collections.Generic.HashSet[string]]::new()

$validTypes = @("G","GPair","GTrpl","GGroup","PN","HII","DrkN","EmN","Neb","RfN","SNR","OCl","GCl","Cl+N","*Ass")
$nebulaTypes = @("PN","HII","DrkN","EmN","Neb","RfN","SNR","Cl+N")

foreach ($csvFile in @($ngcCsv, $addCsv)) {
    $rows = Import-Csv -Path $csvFile -Delimiter ';'
    foreach ($r in $rows) {
        $type = ($r.Type ?? "").Trim()
        if ($validTypes -notcontains $type) { continue }
        $raDeg = Parse-HmsToDeg $r.RA
        $decDeg = Parse-DmsToDeg $r.Dec
        if ($null -eq $raDeg -or $null -eq $decDeg) { continue }

        $rawName = ($r.Name ?? "").Trim()
        $messierNum = ($r.M ?? "").Trim()
        $messierId = if ($messierNum) { "M" + ([int]$messierNum).ToString() } else { "" }
        $commonNames = ($r.'Common names' ?? "").Trim()
        $primaryCommon = if ($commonNames) { ($commonNames.Split(',')[0]).Trim() } else { "" }

        $vMag = Parse-DoubleOrNull $r.'V-Mag'
        $bMag = Parse-DoubleOrNull $r.'B-Mag'
        $mag = if ($null -ne $vMag) { $vMag } elseif ($null -ne $bMag) { $bMag } else { 15.0 }

        $majAx = Parse-DoubleOrNull $r.MajAx
        $minAx = Parse-DoubleOrNull $r.MinAx
        if ($null -eq $majAx -or $majAx -le 0.0) { $majAx = 2.0 }
        if ($null -eq $minAx -or $minAx -le 0.0) { $minAx = $majAx }
        $posAng = Parse-DoubleOrNull $r.PosAng
        if ($null -eq $posAng) { $posAng = 0.0 }

        $keep = $IncludeAllDSOs.IsPresent -or
                ($messierId -ne "") -or
                ($primaryCommon -ne "") -or
                ($mag -le $MaxDsoMag) -or
                ($majAx -ge $MinDsoMajAxArcmin) -or
                (($nebulaTypes -contains $type) -and ($majAx -ge 3.0 -or $mag -le 12.5))

        if (-not $keep) { continue }

        $id = if ($messierId -ne "") { $messierId } else { $rawName }
        if (-not $seenIds.Add($id)) { continue }

        $displayName = if ($messierId -ne "" -and $primaryCommon -ne "") {
            "$messierId ($primaryCommon)"
        } elseif ($messierId -ne "") {
            "$messierId ($rawName)"
        } elseif ($primaryCommon -ne "") {
            "$rawName ($primaryCommon)"
        } else {
            $rawName
        }

        $dsoList.Add([ordered]@{
            id = $id
            catalog_id = $rawName
            messier = $messierId
            name = $displayName
            common_name = $primaryCommon
            type = $type
            constellation = ($r.Const ?? "").Trim()
            ra_deg = [math]::Round($raDeg, 5)
            dec_deg = [math]::Round($decDeg, 5)
            maj_ax_arcmin = [math]::Round($majAx, 2)
            min_ax_arcmin = [math]::Round($minAx, 2)
            pos_ang_deg = [math]::Round($posAng, 1)
            mag = [math]::Round($mag, 2)
        })
    }
}

# Add a few iconic wide-field astrophotography nebulae not in NGC/IC (Sharpless/Barnard/Melotte)
$iconicExtras = @(
    @{ id="Sh2-240"; catalog_id="Sh2-240"; messier=""; name="Sh2-240 (Spaghetti Nebula)"; common_name="Spaghetti Nebula"; type="SNR"; constellation="Tau"; ra_deg=85.125; dec_deg=28.0; maj_ax_arcmin=180.0; min_ax_arcmin=180.0; pos_ang_deg=0.0; mag=12.0 },
    @{ id="Sh2-276"; catalog_id="Sh2-276"; messier=""; name="Sh2-276 (Barnard's Loop)"; common_name="Barnard's Loop"; type="EmN"; constellation="Ori"; ra_deg=85.5; dec_deg=-2.5; maj_ax_arcmin=600.0; min_ax_arcmin=480.0; pos_ang_deg=15.0; mag=10.0 },
    @{ id="Sh2-264"; catalog_id="Sh2-264"; messier=""; name="Sh2-264 (Angelfish Nebula)"; common_name="Angelfish Nebula"; type="EmN"; constellation="Ori"; ra_deg=83.78; dec_deg=9.93; maj_ax_arcmin=390.0; min_ax_arcmin=390.0; pos_ang_deg=0.0; mag=10.0 },
    @{ id="Sh2-155"; catalog_id="Sh2-155"; messier=""; name="Sh2-155 (Cave Nebula)"; common_name="Cave Nebula"; type="EmN"; constellation="Cep"; ra_deg=344.2; dec_deg=62.62; maj_ax_arcmin=50.0; min_ax_arcmin=30.0; pos_ang_deg=45.0; mag=10.0 },
    @{ id="Sh2-171"; catalog_id="Sh2-171"; messier=""; name="Sh2-171 (Question Mark / NGC 7822)"; common_name="Question Mark Nebula"; type="EmN"; constellation="Cep"; ra_deg=1.0; dec_deg=67.15; maj_ax_arcmin=180.0; min_ax_arcmin=120.0; pos_ang_deg=10.0; mag=10.0 },
    @{ id="Sh2-129"; catalog_id="Sh2-129"; messier=""; name="Sh2-129 (Flying Bat & Squid)"; common_name="Flying Bat Nebula"; type="EmN"; constellation="Cep"; ra_deg=317.95; dec_deg=59.98; maj_ax_arcmin=140.0; min_ax_arcmin=140.0; pos_ang_deg=0.0; mag=11.0 },
    @{ id="Sh2-199"; catalog_id="Sh2-199"; messier=""; name="Sh2-199 (Soul Nebula)"; common_name="Soul Nebula"; type="EmN"; constellation="Cas"; ra_deg=43.0; dec_deg=60.43; maj_ax_arcmin=150.0; min_ax_arcmin=75.0; pos_ang_deg=110.0; mag=9.5 },
    @{ id="Mel15"; catalog_id="IC1805"; messier=""; name="IC 1805 (Heart Nebula)"; common_name="Heart Nebula"; type="EmN"; constellation="Cas"; ra_deg=38.17; dec_deg=61.45; maj_ax_arcmin=150.0; min_ax_arcmin=150.0; pos_ang_deg=0.0; mag=6.5 },
    @{ id="RhoOph"; catalog_id="IC4604"; messier=""; name="Rho Ophiuchi Cloud Complex"; common_name="Rho Ophiuchi Complex"; type="RfN"; constellation="Oph"; ra_deg=246.4; dec_deg=-24.45; maj_ax_arcmin=270.0; min_ax_arcmin=270.0; pos_ang_deg=0.0; mag=6.0 },
    @{ id="CygnusWall"; catalog_id="NGC7000"; messier=""; name="Cygnus Region (Sadr + North America)"; common_name="Cygnus Complex"; type="EmN"; constellation="Cyg"; ra_deg=309.5; dec_deg=42.5; maj_ax_arcmin=480.0; min_ax_arcmin=360.0; pos_ang_deg=35.0; mag=5.0 }
)
foreach ($ex in $iconicExtras) {
    if ($seenIds.Add($ex.id)) {
        $dsoList.Add($ex)
    }
}

$dsoPayload = [ordered]@{
    format = "skyframes_dso_v1"
    source = "OpenNGC (CC BY-SA 4.0) + curated wide-field regions"
    epoch = "J2000"
    count = $dsoList.Count
    objects = $dsoList
}
$dsoOut = Join-Path $OutDir "dso_starter.json"
$dsoPayload | ConvertTo-Json -Depth 5 -Compress | Set-Content -Path $dsoOut -Encoding UTF8
Write-Host "  Wrote $($dsoList.Count) DSOs to $dsoOut"

# 3. Build Constellations JSON from d3-celestial
Write-Host "Building constellations.json..."
$conLines = Get-Content -Raw $conLinesJson | ConvertFrom-Json
$conMeta = Get-Content -Raw $conMetaJson | ConvertFrom-Json

$metaById = @{}
foreach ($f in $conMeta.features) {
    $coords = $f.geometry.coordinates
    $ra = [double]$coords[0]
    if ($ra -lt 0.0) { $ra += 360.0 }
    $metaById[$f.id] = @{
        name = $f.properties.name
        ra_deg = [math]::Round($ra, 4)
        dec_deg = [math]::Round([double]$coords[1], 4)
    }
}

$conOutList = [System.Collections.Generic.List[object]]::new()
foreach ($f in $conLines.features) {
    $cid = $f.id
    $meta = $metaById[$cid]
    $lines = [System.Collections.Generic.List[object]]::new()
    foreach ($poly in $f.geometry.coordinates) {
        $pts = [System.Collections.Generic.List[object]]::new()
        foreach ($pt in $poly) {
            $ra = [double]$pt[0]
            if ($ra -lt 0.0) { $ra += 360.0 }
            $dec = [double]$pt[1]
            $pts.Add(@([math]::Round($ra, 4), [math]::Round($dec, 4)))
        }
        $lines.Add($pts)
    }
    $conOutList.Add([ordered]@{
        id = $cid
        name = if ($meta) { $meta.name } else { $cid }
        label_ra_deg = if ($meta) { $meta.ra_deg } else { 0.0 }
        label_dec_deg = if ($meta) { $meta.dec_deg } else { 0.0 }
        lines = $lines
    })
}

$conPayload = [ordered]@{
    format = "skyframes_constellations_v1"
    source = "d3-celestial (MIT License)"
    epoch = "J2000"
    count = $conOutList.Count
    constellations = $conOutList
}
$conOut = Join-Path $OutDir "constellations.json"
$conPayload | ConvertTo-Json -Depth 6 -Compress | Set-Content -Path $conOut -Encoding UTF8
Write-Host "  Wrote $($conOutList.Count) constellations to $conOut"

# Create README for extensible custom catalogs
$extraReadme = @"
Skyframes Extensible Catalogs Folder
====================================
Drop any additional .json files here (or into user://catalogs/ at runtime) to add more stars or deep-sky objects.

DSO file format:
{
  "format": "skyframes_dso_v1",
  "objects": [
    {
      "id": "LDN1251",
      "catalog_id": "LDN1251",
      "messier": "",
      "name": "LDN 1251 (Rotten Fish Nebula)",
      "common_name": "Rotten Fish Nebula",
      "type": "DrkN",
      "constellation": "Cep",
      "ra_deg": 339.75,
      "dec_deg": 75.25,
      "maj_ax_arcmin": 45.0,
      "min_ax_arcmin": 20.0,
      "pos_ang_deg": 90.0,
      "mag": 14.0
    }
  ]
}

To expand the built-in HYG/OpenNGC starter catalogs directly, run:
  pwsh -File data/tools/build_catalogs.ps1 -MaxStarMag 8.5 -IncludeAllDSOs
"@
Set-Content -Path (Join-Path $ExtraDir "README.txt") -Value $extraReadme -Encoding UTF8
Write-Host "Catalog generation complete."
