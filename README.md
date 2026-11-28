<p align="center">
  <img src="docs/icon.png" width="128" alt="Snowdrift icon">
</p>

<h1 align="center">Snowdrift</h1>

<p align="center">
  Real-feeling snow for your Mac desktop. It falls, piles up on your windows and the Dock, and scatters when you brush it with the cursor.<br>
  <b>~30 MB RAM · under 1 MB download · no dependencies</b>
</p>

<p align="center">
  <a href="https://github.com/F1m0k/snowdrift/releases/latest/download/Snowdrift.dmg"><b>⬇ Download Snowdrift.dmg</b></a>
  &nbsp;·&nbsp;
  <a href="https://f1m0k.github.io/snowdrift/">Website</a>
  &nbsp;·&nbsp;
  <a href="#-русский">Русский</a>
</p>

---

## 🇬🇧 English

### Features

- **Realistic snowfall.** Flakes have depth, drift, sway and get caught in gusts of wind.
- **Snow piles up** on the tops of windows and on the Dock, with soft, rounded drifts that spill off the edges.
- **Brush it away.** Move the cursor through a drift and the snow flies up and falls again.
- **Move or close a window** and its snow falls off. Minimize it and the drift comes back with it.
- **Two modes:** snow *over* your windows, or *behind* them as a live wallpaper. Drifts form in both.
- **Follow real weather (optional).** Snow falls only when it is actually snowing where you are. Light snow, heavy snow and wind come from the forecast.
- **Steps aside for full-screen apps.** It pauses completely and your drifts stay put. It resumes the moment you leave full screen.
- **Lightweight.** About 30 MB of RAM. When nothing is moving it drops to 15 fps.
- Menu bar only (no Dock icon), English and Russian interface, macOS 13 Ventura or later, Apple Silicon and Intel.

### Install

1. [Download **Snowdrift.dmg**](https://github.com/F1m0k/snowdrift/releases/latest/download/Snowdrift.dmg) and open it.
2. Drag **Snowdrift** into the **Applications** folder.
3. Open Snowdrift from Applications.

> **"Snowdrift can't be opened" / "Apple could not verify…"**
> The app is free and open source, so it isn't signed with a paid Apple Developer ID. macOS shows this warning once.
> To open it: **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to Snowdrift.
> Or run this once in Terminal:
> ```bash
> xattr -dr com.apple.quarantine /Applications/Snowdrift.app
> ```

A ❄ icon appears in the menu bar. That's the whole app.

### Optional permissions

| Permission | What it's for | Without it |
|---|---|---|
| **Accessibility** | Measures the exact size of the Dock so the drift sits perfectly on it | The Dock size is estimated |
| **Location** | Only for "Follow real weather" (approximate, about 1 km) | Use **Set city…** instead |

Weather comes from [Open-Meteo](https://open-meteo.com), a free service with no account or key. It is checked every 15 minutes, and only rounded coordinates are sent. Nothing else leaves your Mac.

### Menu

| Item | |
|---|---|
| Snow is on / off | ⌘S |
| Over windows / Behind windows | where the snow is drawn |
| Follow real weather | snow only when it snows outside |
| Snowfall · Wind | Light / Normal / Blizzard · Calm / Breeze / Strong |
| Pile up on windows · on the Dock | turn drifts on or off |
| Shake off all snow | ⌘K |
| Energy saver | 30 fps |
| Launch at login | |
| Uninstall Snowdrift… | removes everything (see below) |

### Uninstall

- **Easiest:** ❄ menu → **Uninstall Snowdrift…**. This removes launch-at-login, deletes the settings and moves the app to the Trash.
- **Or by hand:** quit Snowdrift and drag it from Applications to the Trash. Its only other file is `~/Library/Preferences/io.github.f1m0k.snowdrift.plist`.
- If you granted Accessibility, you can also remove Snowdrift from **System Settings → Privacy & Security → Accessibility**.

### Build from source

Requires Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/F1m0k/snowdrift.git
cd snowdrift
./build.sh        # → build/Snowdrift.app and build/Snowdrift.dmg
```

Code: [`Sources/main.swift`](Sources/main.swift) contains the snow, drifts and menu. [`Sources/Weather.swift`](Sources/Weather.swift) contains the weather sync.

---

## 🇷🇺 Русский

### Возможности

- **Живой снегопад:** снежинки на разной глубине, покачиваются и летят по ветру с порывами.
- **Снег копится** на верхних кромках окон и на Доке. Сугробы получаются мягкими и округлыми и осыпаются с краёв.
- **Смахни мышкой:** проведи курсором по сугробу, и снег взлетит облачком и упадёт снова.
- **Сдвинул или закрыл окно — снег ссыпается.** Свернул — сугроб вернётся вместе с окном.
- **Два режима:** снег *поверх окон* или *на фоне, за окнами*, как живые обои. Сугробы растут в обоих.
- **Снег по погоде (по желанию):** снег идёт, только когда он идёт у тебя за окном. Сила снегопада и ветер берутся из прогноза.
- **Не мешает полноэкранным приложениям:** полностью замирает, сугробы остаются на месте. Выходишь из полного экрана — снег сразу продолжает идти.
- **Лёгкий:** около 30 МБ ОЗУ. Когда ничего не движется, работает на 15 кадрах в секунду.
- Только иконка в строке меню, без значка в Доке. Интерфейс на русском и английском. macOS 13 Ventura и новее, Apple Silicon и Intel.

### Установка

1. [Скачай **Snowdrift.dmg**](https://github.com/F1m0k/snowdrift/releases/latest/download/Snowdrift.dmg) и открой его.
2. Перетащи **Snowdrift** в папку **Программы** (Applications).
3. Запусти Snowdrift из «Программ».

> **«Не удаётся открыть Snowdrift» / «Apple не может проверить…»**
> Приложение бесплатное и с открытым кодом, оно не подписано платным сертификатом Apple. macOS предупредит об этом один раз.
> Чтобы открыть: **Системные настройки → Конфиденциальность и безопасность**, пролистай вниз и нажми **«Всё равно открыть»** рядом со Snowdrift.
> Или выполни один раз в Терминале:
> ```bash
> xattr -dr com.apple.quarantine /Applications/Snowdrift.app
> ```

В строке меню появится иконка ❄. Это и есть всё приложение.

### Необязательные разрешения

| Разрешение | Зачем | Без него |
|---|---|---|
| **Универсальный доступ** | Точно узнать размер Дока, чтобы сугроб лёг ровно по нему | Размер Дока оценивается приблизительно |
| **Геопозиция** | Только для «Снег по погоде» (примерно, около 1 км) | Можно указать город вручную: **«Указать город…»** |

Погода берётся из [Open-Meteo](https://open-meteo.com), это бесплатный сервис без регистрации и ключей. Запрос делается раз в 15 минут, отправляются только округлённые координаты. Больше ничего с твоего Mac не уходит.

### Меню

| Пункт | |
|---|---|
| Снег идёт / выключен | ⌘S |
| Поверх окон / На фоне, за окнами | где рисуется снег |
| Снег по погоде | снег, только когда он идёт на улице |
| Сила снегопада · Ветер | Лёгкий / Обычный / Метель · Штиль / Ветерок / Сильный |
| Сугробы на окнах · на Доке | включить или выключить сугробы |
| Стряхнуть весь снег | ⌘K |
| Экономия энергии | 30 кадров в секунду |
| Запускать при входе | |
| Удалить Snowdrift… | удаляет всё (см. ниже) |

### Удаление

- **Проще всего:** меню ❄ → **«Удалить Snowdrift…»**. Это отключит автозапуск, удалит настройки и переместит приложение в Корзину.
- **Или вручную:** закрой Snowdrift и перетащи его из «Программ» в Корзину. Кроме самого приложения, есть только файл настроек `~/Library/Preferences/io.github.f1m0k.snowdrift.plist`.
- Если ты выдавал «Универсальный доступ», Snowdrift можно убрать и из списка в **Системные настройки → Конфиденциальность и безопасность → Универсальный доступ**.

### Сборка из исходников

Нужны Command Line Tools от Xcode (`xcode-select --install`).

```bash
git clone https://github.com/F1m0k/snowdrift.git
cd snowdrift
./build.sh        # → build/Snowdrift.app и build/Snowdrift.dmg
```

---

<p align="center">MIT License · © 2026 F1m0k</p>
