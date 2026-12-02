# YnoAds

Личное приложение для iPhone. На домашнем экране имя **YnoAds**, идентификатор `dev.ynoads.app`. Внутри — мобильная страница в `WKWebView`, со своим списком блокировки.

Приложение ставится себе через Xcode бесплатным Apple ID. IPA никому не передаётся. Бесплатный профиль держит на телефоне не больше трёх сторонних приложений. Чужие приложения ради слота не удаляются.

## Что умеет

- Старт с `https://www.youtube.com/` и user agent текущего мобильного Safari. Редирект на `m.youtube.com` остаётся как есть.
- Внутри приложения остаются `youtube.com`, `youtube-nocookie.com`, `googlevideo.com` и `accounts.google.com`. Остальные адреса открываются в Safari.
- Блокировка по uBlock Quick fixes. Своих scriptlet-ов нет. На `accounts.google.com` внедрённого кода нет.
- Поток ролика не режется: к списку дописывается `@@||googlevideo.com/videoplayback^`.
- Обновление списка потянуть вниз, назад свайпом от левого или правого края.
- Подсказка сохранённого пароля только на полях входа Google. Пароль в приложении не хранится.
- Звук в фоне и системная картинка в картинке. Окошко появляется, когда ролик на весь экран и приложение уходит в фон. Свой переход в это окошко не запускается: iOS делает его сама, а повторный выход из полного экрана в тот же момент закрывает приложение.

Пока нет экрана скачанного, SponsorBlock и отдельной цели для Shorts.

## Требования

- Xcode с iOS SDK 26 или новее
- iPhone с iOS 26 или новее, режим разработчика включён
- Personal Team в подписи цели `youtube-no-ads`

Цель сборки — только iPhone, портрет и обе ландшафтные ориентации.

## Сборка и установка

Схема называется `youtube-no-ads`, продукт — `YnoAds.app`.

```sh
xcodebuild -project youtube-no-ads.xcodeproj -scheme youtube-no-ads -destination 'id=<UDID>' -allowProvisioningUpdates -skipPackagePluginValidation -skipMacroValidation -configuration Debug build
```

Флаги `-skipPackagePluginValidation` и `-skipMacroValidation` нужны из-за плагина GenerateVersion у SafariConverterLib.

Готовое приложение:

```text
~/Library/Developer/Xcode/DerivedData/youtube-no-ads-*/Build/Products/Debug-iphoneos/YnoAds.app
```

Установка и запуск:

```sh
xcrun devicectl device install app --device <UDID> /path/to/YnoAds.app
xcrun devicectl device process launch --device <UDID> dev.ynoads.app
```

Переподпись сохраняет данные `WKWebsiteDataStore`. Удаление приложения их стирает.

Симулятор гоняет модульные тесты, но не закрывает приёмку роликов и картинки в картинке.

## Тесты

```sh
xcodebuild test -project youtube-no-ads.xcodeproj -scheme youtube-no-ads -destination 'platform=iOS Simulator,name=iPhone 17' -skipPackagePluginValidation -skipMacroValidation -only-testing:youtube-no-adsTests
```

## Как устроена блокировка

Список один: [uBlock Quick fixes](https://ublockorigin.github.io/uAssetsCDN/filters/quick-fixes.txt). Если CDN недоступен, берётся копия с raw GitHub. Снимок лежит в `YnoAds/Resources/quick-fixes.txt`. Более новый успешный кэш — в Application Support. Свежая копия качается на холодном старте, перезагрузка страницы список заново не качает.

Чужие строки не переписываются. Алиас `www.youtube.com` → `m.youtube.com` ставится только у cosmetic- и scriptlet-строк (`##`, `#%#`, `#@#` и соседние), если мобильного хоста в строке ещё нет. Сетевые правила `||` и аргументы scriptlet-ов не меняются.

Конвертация идёт через SafariConverterLib 4.3.2 с advanced blocking. Модификаторы, которые Safari не применяет (`replace`, `redirect`, `header`, `uritransform`, `strict1p`, `strict3p`), отбрасываются до конвертации. Trusted-scriptlet-ы берутся только из Quick fixes и исполняются только на `youtube.com` и `youtube-nocookie.com`.

`WKWebView` доступен Web Inspector с Mac. Отдельного экрана логов и выключателя блокировки нет.

## Исходники

| Путь | Зачем |
| --- | --- |
| `YnoAds/YnoAdsApp.swift` | Точка входа и контейнер SwiftData |
| `YnoAds/PlayerScreen.swift` | Экран плеера |
| `YnoAds/YouTubeWebView.swift` | `WKWebView`, жесты, аудиосессия |
| `YnoAds/FilterPipeline.swift` | Загрузка списка, scriptlet-ы, защита перехода в картинку в картинке |
| `YnoAds/DomainAlias.swift` | Алиас мобильного хоста и отсев неподдерживаемых правил |
| `YnoAds/NavigationPolicy.swift` | Какие хосты остаются в приложении |
| `YnoAds/PasswordAutofill.swift` | Подсказка пароля на входе Google |
| `YnoAds/AppDatabase.swift` | Имя аккаунта и каталог скачанного |
| `YnoAds/Resources/` | Снимок Quick fixes и runtime scriptlet-ов |

## Лицензии зависимостей

- [SafariConverterLib](https://github.com/AdguardTeam/SafariConverterLib) 4.3.2, продукт `ContentBlockerConverter`
- Runtime scriptlet-ов — vendored `@adguard/scriptlets` 2.3.1, GPL-3.0. Текст лицензии: `YnoAds/Resources/Scriptlets-LICENSE.txt`. Заголовки GPL-3.0 не снимаются.
