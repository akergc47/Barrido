#!/usr/bin/env python3
"""Genera altstore-source.json (fuente para AltStore / SideStore).

Uso: make_source.py <owner/repo> <rama> <versión> <build> <ruta del ipa> <notas>
"""
import datetime
import json
import os
import sys

repo, branch, version, build, ipa, notes = sys.argv[1:7]
tag = f"build-{build}"
source = {
    "name": "Barrido",
    "identifier": f"io.github.{repo.replace('/', '.').lower()}.barrido",
    "subtitle": "Limpia tu fototeca",
    "website": f"https://github.com/{repo}",
    "apps": [{
        "name": "Barrido",
        "bundleIdentifier": "com.barrido.app",
        "developerName": repo.split("/")[0],
        "subtitle": "Borra fotos y videos por lotes",
        "localizedDescription": "Desliza para guardar o borrar y libera espacio en tu iPhone.",
        "iconURL": f"https://raw.githubusercontent.com/{repo}/{branch}/App/Assets.xcassets/AppIcon.appiconset/icon.png",
        "tintColor": "7C5CFF",
        "category": "photo-video",
        "versions": [{
            "version": version,
            "buildVersion": build,
            "date": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "localizedDescription": notes or f"Compilación {build}",
            "downloadURL": f"https://github.com/{repo}/releases/download/{tag}/Barrido.ipa",
            "size": os.path.getsize(ipa),
            "minOSVersion": "17.0",
        }],
        "appPermissions": {
            "entitlements": [],
            "privacy": {"NSPhotoLibraryUsageDescription": "Muestra tus fotos y videos para que elijas cuáles borrar.",
                        "NSFaceIDUsageDescription": "Protege tus fotos y videos ocultos."},
        },
    }],
    "news": [],
}
with open("altstore-source.json", "w") as f:
    json.dump(source, f, indent=2, ensure_ascii=False)
print(json.dumps(source, indent=2, ensure_ascii=False)[:600])
