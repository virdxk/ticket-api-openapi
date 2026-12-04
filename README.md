# Ticket, Booking and Person API

Комплект содержит:

- `ticket-service.yaml` — спецификацию OpenAPI 3.0.3 первого сервиса `/tickets` (коллекция Ticket).
- `booking-service.yaml` — спецификацию второго сервиса `/booking`: CRUD бронирований,
  продажа VIP-копии и отмена бронирований человека.
- `person-service.yaml` — спецификацию третьего сервиса `/persons` (коллекция Person).
- `index.html` — интерактивную документацию Swagger UI со списком всех трёх спецификаций.
- `swagger-ui/` — локальная копия Swagger UI 5.27.1, документация открывается без CDN.

Развёрнутая документация: <https://se.ifmo.ru/~s412939/>.

## Просмотр Swagger UI

Из корня репозитория запустите любой статический HTTP-сервер, например:

```bash
python3 -m http.server 8081
```

После этого откройте <http://localhost:8081/>. Запуск `index.html` напрямую через
`file://` может не загрузить спецификации из-за ограничений браузера.

## Сборка и запуск

### Лабораторная №3 локально

Нужны JDK 17, Maven и Docker Compose. Из корня репозитория выполните:

```bash
mvn clean package
docker compose -f deploy/lab3/compose.yml up -d --wait
```

Compose запускает `*-boot.war` прикладных сервисов и `cloud-infra.jar`, собранные Maven.
API доступно через Zuul на `http://localhost:8080` по прежним путям
`/ticket-service/tickets`, `/person-service/persons`, `/booking-service/booking/bookings`.
Ticket и Person получают общую конфигурацию из Config Server и регистрируются в Eureka.
Zuul передаёт их запросы через Ribbon, который получает список экземпляров из Eureka.
Маршрут Booking идёт через HAProxy, который по очереди выбирает экземпляры на портах
8083 и 8084. Оба используют одну PostgreSQL. Booking обращается к Ticket и Person через Zuul.
Инфраструктурный модуль использует Spring Cloud Hoxton и Java 11 для совместимости с
Zuul и Ribbon. Контейнеры прикладных сервисов работают на Java 17.

Существующий клиент запускается с адресом локального Zuul:

```bash
cd client
npm ci --registry=https://registry.npmjs.org --replace-registry-host=always
VITE_API_TARGET=http://localhost:8080 npm run dev
```

Если порт занят, задайте `GATEWAY_PORT` при запуске Compose и укажите тот же порт
в `VITE_API_TARGET`. Выбор экземпляра Booking виден в `docker compose -f deploy/lab3/compose.yml logs haproxy`.
Для остановки из корня репозитория используйте `docker compose -f deploy/lab3/compose.yml down`.

### Переменные окружения

Все три сервиса читают подключение к PostgreSQL из окружения:

- `DB_URL` — JDBC-URL, например `jdbc:postgresql://pg:5432/studs`;
- `DB_USER` — имя пользователя;
- `DB_PASSWORD` — пароль.

Ticket и Person получают адрес Config Server из `CONFIG_SERVER_URL`.
Booking получает адрес Zuul из `GATEWAY_URL`.
Инструкции для лабораторной №2 и её развёртывания на helios описаны в ветке `main`.

### Клиент

```bash
cd client
npm ci
npm run dev    # dev-сервер Vite
npm run build  # статическая сборка в client/dist
```

По умолчанию клиент обращается к API по относительным путям того же origin
(`/ticket-service`, `/person-service`, `/booking-service`); dev-сервер
проксирует эти префиксы на `VITE_API_TARGET` (по умолчанию
`https://se.ifmo.ru`). Иной базовый URL API задаётся через `VITE_API_BASE`:

```bash
VITE_API_BASE=https://se.ifmo.ru/~s412939 npm run build
```

## Принятые решения

- Ticket Service и Person Service друг о друге не знают. Связь человека с билетом
  хранит только Booking Service в виде бронирования.
- Нумерация страниц начинается с 1, размер страницы ограничен 100 элементами.
- Фильтр списка — повторяемый параметр `filter=<поле><оператор><значение>`,
  операторы `=`, `!=`, `>`, `>=`, `<`, `<=`, `~` (содержит подстроку). Фильтры
  объединяются через `AND`, например `?filter=price>=100&filter=name~концерт`.
- `sort` повторяется для многоуровневой сортировки, например
  `?sort=price,desc&sort=name,asc`.
- Обновление выполняется методом `PATCH` в формате JSON Merge Patch: передаются
  только изменяемые поля, `null` очищает nullable-поле.
- Ошибка возвращается объектом `Error` с полями `message` и `time`. В ответе `422`
  добавляется массив `details` с нарушениями по полям JSON запроса.
- Коды ошибок: `400` — некорректный запрос, `404` — ресурс не найден, `422` —
  нарушение ограничений модели, `500` — внутренняя ошибка (во всех операциях),
  `503` — недоступен Ticket Service или Person Service (только в Booking Service).
- Продажа VIP-копии исходного билета с `price=null` возвращает `409`, поскольку
  удвоить отсутствующую цену невозможно.
