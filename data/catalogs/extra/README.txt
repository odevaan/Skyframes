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
