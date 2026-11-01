<p align="center">
  <b>Русский</b> · <a href="README.en.md">English</a>
</p>

<p align="center">
  <img src="Sources/CodexLimitBar/Resources/AppIcon.svg" alt="Codex Limit Bar" width="150" />
</p>

<h1 align="center">Codex Limit Bar</h1>

<p align="center">
  Нативный индикатор оставшихся лимитов OpenAI Codex для строки меню macOS.
</p>

<p align="center">
  <a href="https://github.com/svllvsxprod/codex_limitbar/releases/latest">Скачать последнюю версию</a>
</p>

<table align="center">
  <tr>
    <td align="center" width="760">
      <h3>Поддержите разработку</h3>
      <p>Поддержка помогает развивать приложение, проверять новые версии Codex и готовить подписанные сборки.</p>
      <table align="center">
        <tr>
          <td align="center" width="350"><a href="https://t.me/tribute/app?startapp=dK9j"><img src="docs/readme/support-tribute.svg" width="340" alt="Поддержать разработку через Tribute" /></a></td>
          <td align="center" width="350"><a href="https://nowpayments.io/donation/svllvsx"><img src="docs/readme/support-nowpayments.svg" width="340" alt="Поддержать разработку через NOWPayments" /></a></td>
        </tr>
        <tr>
          <td align="center" colspan="2"><a href="https://t.me/svllvsxprod"><img src="docs/readme/telegram.svg" width="340" alt="Telegram-канал svllvsxprod" /></a></td>
        </tr>
      </table>
    </td>
  </tr>
</table>

<p align="center">
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-F05138?style=for-the-badge&amp;logo=swift&amp;logoColor=white">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-000000?style=for-the-badge&amp;logo=apple&amp;logoColor=white">
  <img alt="Apple Silicon" src="https://img.shields.io/badge/Apple_Silicon-ready-555555?style=for-the-badge&amp;logo=apple&amp;logoColor=white">
  <img alt="Release 0.5.0" src="https://img.shields.io/badge/release-0.5.0-18A66A?style=for-the-badge">
</p>

<p align="center">
  <a href="#возможности">Возможности</a> ·
  <a href="#установка">Установка</a> ·
  <a href="#безопасность">Безопасность</a> ·
  <a href="#разработка">Разработка</a> ·
  <a href="#ограничения">Ограничения</a>
</p>

## О Проекте

Codex Limit Bar живёт только в строке меню и показывает фактический оставшийся процент Codex, длительность окна и время следующего сброса. Приложение не создаёт обычное окно и не занимает место в Dock.

Данные обновляются сразу после запуска и затем каждые три минуты в фоне. Последний успешный результат сохраняется как stale snapshot при временной ошибке.

Проект является независимой утилитой и не аффилирован с OpenAI.

## Интерфейс

<p align="center">
  <img src="docs/readme/screenshots/codex-limit-bar.png" alt="Codex Limit Bar в строке меню macOS" width="560" />
</p>

## Возможности

- Фактический остаток основного недельного или короткого окна Codex.
- Дополнительные лимиты моделей, если они присутствуют в ответе аккаунта.
- Точное локальное время следующего сброса.
- Количество доступных ручных сбросов; «—», если сервер не предоставил данные.
- Необязательные балансы Tripo Studio, подписки ElevenLabs и vidIQ. В меню видны только подключённые сервисы.
- Состояния загрузки, stale data, истёкшей авторизации, rate limit, сети, VPN-gate и неизвестного формата.
- Ручное обновление без параллельных дублирующихся запросов.
- Фоновое обновление лимитов каждые три минуты, даже когда панель закрыта.
- Управляемый автозапуск через системный `SMAppService`: шестерёнка → «Запускать при входе в систему».
- Автономный ChatGPT device login с хранением собственной сессии в macOS Keychain.
- Динамический процент остатка рядом с иконкой OpenAI в строке меню.
- Накопленная метрика расхода основного Codex-окна за текущий день.
- Автоматическая локализация интерфейса на английский или русский язык системы.
- Нативный интерфейс на SwiftUI и AppKit; обновления GitHub через Sparkle 2.

## Установка

1. Скачайте `Codex-Limit-Bar-0.5.0.dmg` из [GitHub Releases](https://github.com/svllvsxprod/codex_limitbar/releases/latest).
2. Откройте DMG и перенесите `Codex Limit Bar.app` в `Applications`.
3. Запустите приложение. Для ad-hoc сборки macOS может потребовать первый запуск через контекстное меню **Открыть**.
4. В панели приложения нажмите **Автономный вход**, вставьте скопированный код на открывшейся странице ChatGPT и завершите авторизацию.
5. Для автозапуска откройте шестерёнку в правом верхнем углу панели и включите **Запускать при входе в систему**. Если macOS требует разрешения, нажмите **Открыть объекты входа…** и разрешите запуск в системных настройках. Приложение должно быть запущено из `Applications`.

При первом запуске из `Applications` приложение сразу предлагает включить автозапуск. Кнопка «Не сейчас» откладывает настройку; повторно предложение не появляется.

Автозапуск включается только по выбору пользователя. Уже зарегистрированный автозапуск сохраняется при обновлении; отключение в настройках macOS учитывается приложением.

До автономного входа приложение может временно использовать локальную авторизацию Codex CLI или OpenCode как read-only fallback. После входа Codex Limit Bar хранит и обновляет собственную сессию независимо от запущенного OpenCode.

## Обновления GitHub

Начиная с 0.4.0 приложение проверяет обновления каждые шесть часов. В меню появляется предложение новой версии; в настройках доступны переключатель проверки и кнопка **Проверить обновления…**. Установка выполняется после подтверждения: Sparkle скачивает обновление, проверяет подпись, заменяет приложение и перезапускает его.

Лента обновлений и архивы подписаны Ed25519. Проверка GitHub не отправляет токены ChatGPT, а сбор системной статистики Sparkle отключён. Для первого перехода с 0.3.0 или более ранней версии установите DMG вручную.

## Балансы других сервисов

Откройте шестерёнку → **Сервисы и кредиты**. Каждый сервис подключается отдельно и появляется в основном меню только после успешной проверки.

- **Tripo Studio:** нажмите «Подключить» и войдите в аккаунт в открывшемся окне. Это баланс сайта Studio, а не отдельного Tripo API. Сессия хранится в отдельном профиле WebKit этого приложения.
- **ElevenLabs:** создайте ключ с доступом **User: Read** в аккаунте своей подписки, вставьте его в защищённое поле и нажмите «Проверить и сохранить». Показывается остаток включённых кредитов (`character_limit − character_count`); разрешённый платный перерасход не прибавляется к остатку.
- **vidIQ:** создайте ключ в **Account Settings → MCP**, затем проверьте и сохраните его в приложении. Показывается общий остаток, включая дополнительные кредиты; проверка баланса бесплатна.

Ключи ElevenLabs и vidIQ хранятся в macOS Keychain. Обновление выполняется каждые три минуты, при пробуждении Mac и по кнопке «Обновить». При ошибке старые данные помечаются как устаревшие. «Отключить» удаляет ключ или отдельную локальную сессию Tripo, убирает сервис из меню и прекращает его опрос.

Карточки имеют единый стиль и иконки сервисов; сортировка идёт по общему остатку кредитов по убыванию. Полосы показывают **остаток** относительно лимита периода, как у Codex. Подписка и дополнительные кредиты отображаются отдельно, если источник разделяет эти суммы. Нажмите на карточку, чтобы увидеть дату следующего пополнения и время последней проверки. Стандартные сочетания клавиш, включая ⌘V, работают в полях ключей и окне Tripo.

Тариф ElevenLabs и лимит периода берутся из аккаунта. Название тарифа vidIQ сопоставляется по опубликованным лимитам; для Tripo используется таблица известных тарифов Studio. Неизвестный лимит не заменяется предположением.

Способы получения данных и ограничения: [источники балансов](docs/credit-sources.md).

## Проверка VPN

Перед каждым запросом к OpenAI приложение параллельно отправляет credential-free `HEAD` запросы к YouTube, Speedtest и WhatsApp.

- Если отвечает хотя бы один сервис, запрос к OpenAI разрешается.
- Если недоступны все три сервиса, приложение не читает локальный токен и не обращается к OpenAI.
- Таймаут каждой проверки составляет 5 секунд.

Это продуктовая эвристика доступности, а не проверка конкретного VPN-интерфейса или маршрута.

## Архитектура

```text
NSStatusItem + NSPopover
  -> UsageStore
  -> PublicServiceConnectivityGate
  -> ChatGPTAuthManager / Keychain
  -> LocalChatGPTAuthLoader fallback
  -> LiveCodexUsageProvider
  -> chatgpt.com/backend-api/wham/usage
```

- UI зависит от `CodexUsageProviding`, а не от transport response.
- Парсер, OAuth retry, локальная авторизация, wake refresh, VPN-gate и refresh state тестируются отдельно.
- Refresh-запросы coalesce и не создают параллельный polling loop.
- Release pipeline собирает `.app`, `.icns`, DMG, SHA-256 checksum и подписанный `appcast.xml`.

## Безопасность

- Токены никогда не записываются в код, fixtures, logs или release artifacts.
- Auth-файлы принимаются только с приватными POSIX-правами без доступа group/other.
- Собственная OAuth-сессия Codex Limit Bar хранится как generic password в macOS Keychain.
- Токен хранится только в памяти и отправляется исключительно на точный HTTPS origin `chatgpt.com`.
- VPN-проверки не получают токен, account ID или другие OpenAI credentials.
- Используются ephemeral `URLSession`, отключённый URL cache и bounded timeouts.
- Приложение только читает auth-файлы Codex/OpenCode и никогда их не изменяет; обновляется только собственная Keychain-сессия.

Подробности источника данных: [`docs/usage-source.md`](docs/usage-source.md).

## Разработка

Требования:

- macOS 14 или новее.
- Xcode 26 / Swift 6.2 или новее.
- Apple Silicon для текущего готового DMG.

```bash
swift test
swift run CodexLimitBar
```

Сборка app bundle:

```bash
./scripts/build-app.sh
open dist/CodexLimitBar.app
```

Сборка DMG:

```bash
./scripts/build-dmg.sh
```

DMG, SHA-256 checksum и подписанный `appcast.xml` будут записаны в `release/`. Для подписи нужен существующий ключ Sparkle в Keychain; инструкция публикации — [`release/README.md`](release/README.md).

## Ограничения

- `wham/usage` используется официальным open-source Codex client, но не документирован как стабильный публичный API.
- Fallback на локальный OpenCode OAuth является неподдерживаемой интеграцией и может измениться вместе с форматом OpenCode auth.
- Приложение не обновляет и не принимает во владение OAuth credentials другого клиента; автономный device login создаёт отдельную app-owned сессию.
- Текущий публичный DMG собран для Apple Silicon.
- Сборка подписана ad-hoc и не нотарифицирована Apple; для публичной production-дистрибуции потребуется Developer ID и notarization.
- macOS может потребовать ручное подтверждение login item.
- Дневной расход вычисляется по наблюдаемым изменениям `used_percent`; время, когда приложение не работало, восстановить из API нельзя.
