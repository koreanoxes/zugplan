# Zugplan → ПК: протокол синхронизации поездок (версия 1)

Телефон (Zugplan) передаёт поездки, за которыми следит (🔔 / вкладка «Слежу»),
программе «Dynamic Island» на Windows по локальной сети. Дальше ПК ведёт отсчёт сам
и обновляет задержки через Transitous.

## Обнаружение

- ПК слушает HTTP на TCP-порту **47390** (по умолчанию, можно поменять в настройках ПК).
- ПК объявляет Bonjour-сервис **`_zugplan._tcp`** на этом порту, имя сервиса — имя компьютера.
  На Windows: `DNSServiceRegister` из `dnssd.dll` (ставится вместе с Bonjour/iTunes),
  загружать динамически через `LoadLibrary`; если DLL нет — просто без Bonjour.
- На телефоне можно выбрать найденный ПК или ввести адрес вручную: `192.168.1.20:47390`.

## Код подключения

ПК при первом запуске генерирует 4-значный код и показывает его на своём экране настройки.
Телефон отправляет его в каждом запросе заголовком `X-Zugplan-Code: 1234`.
Неверный код → `403`. Код можно сгенерировать заново.

## Запросы

### `GET /zugplan/ping`
Проверка связи. Ответ `200`:
```json
{ "app": "DynamicIsland", "name": "DESKTOP-ABC", "protocol": 1 }
```

### `PUT /zugplan/trips`
Тело — **полный** текущий список поездок (заменяет всё, что было; пустой список = всё отключено).
`Content-Type: application/json; charset=utf-8`. Ответ `204`.

```json
{
  "protocol": 1,
  "sentAt": "2026-12-21T00:15:00Z",
  "trips": [
    {
      "id": "…уникальный ключ поездки…",
      "line": "RE1",
      "product": "regional",
      "color": "#A3366E",
      "direction": "Aachen Hbf",
      "from": "Düsseldorf Hbf",
      "to": "Bielefeld Hbf",
      "platform": "16",
      "plannedDeparture": "2026-12-21T03:22:00Z",
      "departure": "2026-12-21T03:22:00Z",
      "plannedArrival": "2026-12-21T05:30:00Z",
      "arrival": "2026-12-21T05:30:00Z",
      "realtime": false,
      "cancelled": false,
      "changes": 1,
      "legs": [
        {
          "tripId": "20261221_04:22_de-DELFI_1234",
          "line": "RE1",
          "product": "regional",
          "color": "#A3366E",
          "fromName": "Düsseldorf Hbf",
          "fromStopId": "de-DELFI_de:05111:18235:94:16",
          "toName": "Dortmund Hbf",
          "toStopId": "de-DELFI_de:05913:4709:2:7",
          "plannedDeparture": "2026-12-21T03:22:00Z",
          "departure": "2026-12-21T03:22:00Z",
          "plannedArrival": "2026-12-21T04:08:00Z",
          "arrival": "2026-12-21T04:08:00Z",
          "platform": "16"
        }
      ]
    }
  ]
}
```

- Все времена — ISO 8601 в UTC (`Z`).
- `departure`/`arrival` — с учётом задержки, если известна, иначе равны плановым.
- `color` — цвет линии из палитры Zugplan (ICE `#2E4A70`, IC `#5A4A9C`, RE `#A3366E`,
  RB `#C9702A`, S-Bahn `#1F8A4E`, U-Bahn `#2364C4`, трамвай `#D0463B`, автобус `#7A45A8`).
- `legs` — только поездки на транспорте (пешие отрезки не передаются).

## Обновление задержек на ПК

Раз в 60 с для каждой части (`legs[i].tripId`):
`GET https://api.transitous.org/api/v5/trip?tripId=<urlencoded tripId>`
(заголовок `User-Agent: DynamicIsland-Win (personal app)`).

В ответе `legs[0]`: точки `from`, `intermediateStops[]`, `to`. Найти точку с `stopId == fromStopId`
→ её `departure` (факт) и `scheduledDeparture`; точку с `stopId == toStopId` → `arrival` / `scheduledArrival`;
`track` — актуальный путь. Задержки считать настоящими, только если у ноги `realTime == true`.

Поездку убирать с ПК через 10 минут после `arrival` последней части.

## Когда телефон отправляет

- при включении/отключении 🔔 и на вкладке «Слежу»;
- при открытии приложения (на случай, если ПК был выключен);
- кнопкой «Отправить сейчас» в настройках.

В фоне iOS отправлять не даёт — поэтому ПК после получения работает сам.
