# Сборка GhostSound

## Xcode

Откройте `GhostSound.xcodeproj` в Xcode 16 или новее. Выберите общую схему GhostSound, iPhone с iOS 17+ и Run. Локальный режим доступен без настройки SoundCloud. Для установки из Xcode на устройство выберите свою команду в Signing & Capabilities. Сборка не использует сторонние Swift-пакеты.

В macOS список симуляторов выводит `xcrun simctl list devices available`. Подставьте UDID доступного iPhone.

```sh
xcodebuild -project GhostSound.xcodeproj -scheme GhostSound \
  -destination "id=$SIM_UDID" -parallel-testing-enabled NO test
swift test
python3 -m unittest discover -s Broker -v
```

## GitHub Actions и IPA

Workflow **GhostSound iOS** запускается на push, pull request и вручную из Actions. Runner macos-15-intel с Xcode 16.4 запускает переносимые тесты, компилирует SwiftUI-приложение и проходит unit/UI-тесты на установленном iPhone Simulator. После успешных тестов Xcode архивирует Release для generic/platform=iOS с CODE_SIGNING_ALLOWED=NO. Workflow упаковывает GhostSound.app в Payload и загружает артефакты **GhostSound-unsigned**, **GhostSound-test-results** и **GhostSound-screenshots**. Статус и журнал относятся к конкретному SHA в Actions.

Скачайте архив артефакта GhostSound-unsigned и распакуйте внешний ZIP. В AltStore Classic или SideStore откройте My Apps, нажмите **+** и выберите `GhostSound-unsigned.ipa`. Менеджер подписывает приложение вашим Apple ID и устанавливает его. Для бесплатной команды Apple обычно требуется обновление подписи каждые семь дней. Сохраните тот же аккаунт и идентификатор при установке обновлений для сохранения библиотеки. Удаление приложения удаляет импортированные копии аудио.

## Регистрация SoundCloud

1. Получите доступ к официальному API и зарегистрируйте клиент в аккаунте разработчика. В руководстве SoundCloud описана регистрация для Artist Pro. Укажите точный redirect URI `ghostsound://oauth/callback`.
2. На собственном сервере задайте `SC_CLIENT_ID` и `SC_CLIENT_SECRET` в окружении процесса. Для разработки `python3 Broker/app.py` поднимает локальный WSGI на 127.0.0.1:8765. Для рабочего развёртывания используйте WSGI-сервер и HTTPS reverse proxy. Пример команды при установленном Gunicorn — `gunicorn --chdir Broker --bind 127.0.0.1:8765 app:application`. Опубликуйте только POST /token, ограничьте частоту запросов и отключите журналирование тел. Токены и секреты в URL не передаются.
3. Скопируйте `Config/Local.example.xcconfig` в `Config/Local.xcconfig`. Заполните SC_CLIENT_ID и SC_TOKEN_BROKER. В xcconfig используйте запись `https:/$()/your-host/token`, чтобы Xcode сохранил двойной слеш. Ветку и артефакты можно собирать без этих значений. Для настроенной CI-сборки задайте их перед xcodebuild в игнорируемом Local.xcconfig либо передайте как build settings.
4. Пересоберите приложение. В Profile выберите **[ connect SoundCloud ]**. Авторизация открывается в системном ASWebAuthenticationSession. Приложение проверяет state и callback, а сервер отправляет code_verifier и секрет на официальный token endpoint. Access и refresh token сохраняются в Keychain с доступом AfterFirstUnlockThisDeviceOnly. Одновременные запросы используют одно обновление токена.
5. Нажмите **[ sync library ]**. Проверьте личные лайки, подписки и плейлисты. Найдите публичную композицию, откройте плеер и проверьте переход на страницу автора или трека. Создание приватного плейлиста и изменение его названия требуют прав владельца. Проверяйте эти действия на собственном тестовом плейлисте.

## Соответствие API

При реализации сверены официальные руководство, Explorer и атрибуция. Код использует URN из ответа API. Списки аккаунта идут по next_href, а поиск ограничивает размер выдачи. Параметры, требующие идентификации пользователя, используют OAuth. Клиент выбирает AAC HLS 160 кбит/с или MP3 HLS 128 кбит/с из полей ответа streams. Для preview используется доступный фрагмент. Разрешение временного URL и воспроизведение CDN разделены, чтобы заголовок Authorization оставался на api.soundcloud.com. Код обрабатывает 401, 403, 404 и 429. Кэш изображений можно очистить в Profile. «Disconnect» очищает локальную сессию. Серверное управление доступом остаётся в настройках SoundCloud.

[SoundCloud API Guide](https://developers.soundcloud.com/docs/api/guide) · [OpenAPI](https://developers.soundcloud.com/docs/api/explorer/api.json) · [Атрибуция и официальный знак](https://developers.soundcloud.com/docs/api/buttons-logos) · [Условия API](https://developers.soundcloud.com/docs/api/terms-of-use)

## Проверка на устройстве

* Локальная композиция → полный плеер → Equalizer → Bass Boost. Сравните с Flat и выключенной обработкой. Сохраните собственную кривую, перезапустите приложение и выберите её.
* Перемотайте композицию, переключите трек, поставьте на паузу с гарнитуры. Заблокируйте устройство и проверьте заголовок, прогресс и команды.
* Импортируйте файл с обложкой, выберите ASCII и измените размер символов. Проверьте Reduce Motion и переход между приложениями.
* Откройте HLS, проверьте подпись качества и пояснение в Equalizer. Для разрешённого оригинала проверьте загрузку и запуск из Offline в авиарежиме.
