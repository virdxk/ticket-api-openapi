# Лабораторная №4

Ticket и Person публикуют SOAP 1.1 на встроенном Tomcat. Их схемы лежат в ресурсах `soap/`. Booking по-прежнему обращается к прежним REST-адресам. Zuul направляет эти запросы в Mule. Mule вызывает SOAP через тот же Zuul, где Ribbon выбирает экземпляр из Eureka.

```text
Клиент / Booking → Zuul → Mule (REST → SOAP) → Zuul / Ribbon → Ticket или Person
Клиент           → Zuul → HAProxy → Booking
```

Mule преобразует ответы и SOAP Fault в прежние JSON, HTTP-статусы и `Location`. Операции записи принимают в SOAP типизированный `body`. Для передачи исходного REST-тела Mule использует альтернативный элемент `restBody` с base64, чтобы десериализация и валидация выполнялись в сервисе и сохранялось различие между отсутствующим полем и `null`.

## Развёртывание

Для сборки нужны JDK 17, Maven и Node.js. На Helios используются те же Java, Consul, HAProxy и PostgreSQL, что в lab3, плюс Java 17 для Mule. Если он установлен по другому пути, задайте `LAB4_MULE_JAVA` в окружении на сервере. Порт `41404` нужен для локального REST-входа Mule, порт `41393` — для Zuul с REST- и SOAP-маршрутами.

Перед запуском остановите lab3 её скриптом остановки. Обе версии занимают одни и те же порты. Затем запустите `sh deploy/deploy.sh` из lab4. Скрипт собирает WAR и приложение Mule, копирует их в `$HOME/soa/lab4` и при первом запуске устанавливает официальный Mule 4.9.0 с проверкой SHA-256. Для установки Helios должен иметь доступ к репозиторию MuleSoft.

Клиент публикуется под `/lab4/`, прежние REST-адреса остаются под `/ticket-service/`, `/person-service/` и `/booking-service/`. Остановка lab4 выполняется через `sh deploy/stop.sh`.

## Проверка после запуска

- Из окружения Helios запросите WSDL `https://127.0.0.1:41393/soap/ticket/services/ticket.wsdl` и `https://127.0.0.1:41393/soap/person/services/person.wsdl` с `curl --cacert "$HOME/soa/lab4/tls/server.crt"`.
- Через публичный REST проверьте список, создание, обновление и удаление. Для списка проверьте повторяемые `sort` и `filter`. Для Ticket проверьте удаление по типу. При создании проверьте публичный `Location`, а при неизвестном ID — `404` и прежний JSON ошибки.
- Создайте бронь с существующим билетом и человеком. Booking должен получить оба ресурса через Mule. Логи Gateway и Mule находятся в `$HOME/soa/lab4/logs/` и в `$HOME/soa/lab4/mule-standalone-4.9.0/logs/`.
