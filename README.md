# Zugplan — свой клиент расписания DB для iPhone (через AltStore)

Нативное SwiftUI-приложение (iOS 17+) на открытом API Deutsche Bahn
[db-rest / transport.rest v6](https://v6.db.transport.rest/).

**Что умеет**
- Поиск маршрута «откуда → куда», по времени отправления или прибытия
- «Раньше / Позже», детали поездки: пересадки, пути, промежуточные остановки, задержки, сообщения о сбоях
- Фильтр «только региональный транспорт» (для Deutschlandticket)
- Табло отправлений станции с автообновлением раз в минуту
- Избранные и недавние станции (хранятся на телефоне)
- Свой API-сервер в настройках (например, db-rest у себя дома)

## 1. Собрать IPA (Mac не нужен)

На Windows нельзя собрать iOS-приложение, поэтому сборка идёт на бесплатном macOS-раннере GitHub.

1. Создайте **приватный** репозиторий на GitHub и загрузите туда всё содержимое этой папки.
2. Вкладка **Actions** → *Build IPA* → **Run workflow** (или просто push в `main`).
3. Через ~5 минут откройте завершённый запуск → внизу **Artifacts** → скачайте `Zugplan-ipa` (это zip, внутри `Zugplan.ipa`).

IPA не подписана — AltStore подпишет её сам вашим Apple ID.

## 2. Установить на iPhone через AltStore (Windows)

1. Установите **iTunes** и **iCloud** с сайта Apple (не из Microsoft Store), затем **AltServer** с altstore.io.
2. Подключите iPhone кабелем, в трее: AltServer → *Install AltStore* → выберите iPhone, войдите Apple ID.
3. На iPhone: *Настройки → Основные → VPN и управление устройством* → доверьте свой Apple ID.
   *Настройки → Конфиденциальность и безопасность → Режим разработчика* → включить (перезагрузка).
4. Перекиньте `Zugplan.ipa` на iPhone (iCloud Drive / Файлы), откройте AltStore → **My Apps** → **+** → выберите IPA.

С бесплатным Apple ID приложение работает **7 дней** — обновляйте в AltStore (*Refresh All*), пока AltServer запущен на ПК в той же Wi-Fi сети. Лимит — 3 приложения одновременно.

## 3. (Необязательно) Свой источник AltStore

Чтобы обновлять приложение прямо из AltStore:
1. Создайте тег: `git tag v1.0 && git push --tags` — workflow сам выложит `Zugplan.ipa` в Releases.
2. В `altstore-source.json` замените `GITHUB_USER/REPO`, укажите `size` (размер IPA в байтах — есть в логе сборки) и добавьте `icon.png`.
3. Для источника репозиторий должен быть **публичным** (или разместите JSON и IPA где-то ещё).
4. AltStore → **Sources** → **+** → `https://raw.githubusercontent.com/GITHUB_USER/REPO/main/altstore-source.json`.

## API

По умолчанию — `https://v6.db.transport.rest` (бесплатно, лимит ~100 запросов/мин, без ключа).
Если публичный сервер недоступен, можно поднять свой (нужен Docker):

```
docker run -d -p 3000:3000 docker.io/derhuerst/db-rest:6
```

и указать в приложении *Настройки → API-сервер* `http://IP-вашего-ПК:3000`.

Используемые эндпоинты: `/locations`, `/stops/{id}/departures`, `/journeys`.

---
Неофициальное приложение, не связано с Deutsche Bahn AG.
