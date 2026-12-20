"""Собирает altstore-source.json для релиза.

Вызов: python3 scripts/make_source.py <тег, напр. v1.6> <путь к Zugplan.ipa> <owner/repo>
Источник выкладывается вместе с IPA в релиз, AltStore читает его по ссылке
https://github.com/<owner/repo>/releases/latest/download/altstore-source.json
"""
import datetime
import json
import os
import re
import sys

tag, ipa, repo = sys.argv[1], sys.argv[2], sys.argv[3]
version = tag.lstrip("v")

with open("project.yml", encoding="utf-8") as f:
    yml = f.read()
build = re.search(r'CURRENT_PROJECT_VERSION:\s*"?(\d+)', yml).group(1)

notes = os.environ.get("RELEASE_NOTES", "").strip() or f"Версия {version}"

source = {
    "name": "Zugplan",
    "identifier": "com.local.zugplan.source",
    "subtitle": "Личный источник обновлений",
    "apps": [{
        "name": "Zugplan",
        "bundleIdentifier": "com.local.zugplan",
        "developerName": "Zugplan",
        "subtitle": "Поезда и табло отправлений в Германии",
        "localizedDescription": "Неофициальный клиент расписаний: поиск поездок, табло отправлений и прибытий, "
                                "маршруты рейсов, онлайн-задержки, Dynamic Island. Не связан с Deutsche Bahn AG.",
        "iconURL": f"https://raw.githubusercontent.com/{repo}/main/Sources/Assets.xcassets/AppIcon.appiconset/icon-1024.png",
        "tintColor": "#2878F5",
        "versions": [{
            "version": version,
            "buildVersion": build,
            "date": datetime.date.today().isoformat(),
            "localizedDescription": notes,
            "downloadURL": f"https://github.com/{repo}/releases/download/{tag}/Zugplan.ipa",
            "size": os.path.getsize(ipa),
            "minOSVersion": "17.0",
        }],
        "appPermissions": {
            "entitlements": [],
            "privacy": {
                "NSLocalNetworkUsageDescription": "Нужно для подключения к вашему собственному API-серверу в локальной сети."
            },
        },
    }],
    "news": [],
}

with open("altstore-source.json", "w", encoding="utf-8") as f:
    json.dump(source, f, ensure_ascii=False, indent=2)
print(json.dumps(source, ensure_ascii=False, indent=2))
