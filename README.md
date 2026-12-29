<p align="center"><img src="docs/img/icon.png" width="120" alt="Іконка Dotork"></p>
<h1 align="center">Dotork</h1>
<p align="center">Жести на краях і в кутах трекпада Mac.<br>
<a href="https://github.com/slavashootit/dotork/releases/latest/download/Dotork.dmg"><b>Завантажити для Mac</b></a> · <a href="https://slavashootit.github.io/dotork/">Спробувати на сайті</a> · <a href="#english">English</a></p>

![Вікно Dotork](docs/img/window-corner-uk.webp)

| Рух | Що стається спочатку |
|---|---|
| Свайп уздовж лівого краю | яскравість |
| Свайп уздовж правого краю | гучність |
| Тап у верхньому лівому куті | пауза |
| Тап у верхньому правому куті | без звуку |
| Затиснути кут | віяло, до п’яти дій: музика, екран, вікна, програми |

Усе це змінюється у вікні програми. На кут або край можна поставити готову дію, своє сполучення клавіш чи будь-яку програму. Край уміє плавно міняти рівень або виконувати дві різні дії, по одній на кожен бік. Для окремої програми можна додати власний режим, і він вмикатиметься сам, коли вона попереду.

Кожен кут має ще й подвійний тап. Крім готових дій (звук, екран, вікна, перемикання столів, тема, Spotlight, вимкнення екрана) можна поставити швидку команду з програми «Швидкі команди», посилання, файл чи теку або команду терміналу. Кнопка «Перевірити» вгорі вікна показує, що зробив би жест, нічого не виконуючи.

Ще можна:
- поставити дію на тап посередині краю (працює лише там, де вона вибрана);
- зібрати ланцюжок до п'яти дій, які йдуть одна за одною;
- класти свої скрипти й файли в теку `~/Library/Application Support/Dotork/Actions`: вони з'являються в меню дій. Скрипт отримує `DOTORK_MODE`, `DOTORK_APP` і `DOTORK_GESTURE`;
- зберегти всі жести у файл `.dotork` і відкрити його на іншому Маку (шестерня);
- розкласти вікно на половину, чверть, увесь стіл чи по центру; закрити, згорнути чи сховати програму; назад і вперед; правий і середній клік;
- вставити свій текст або сьогоднішню дату, змінити розкладку, знайти виділене в Google (буфер обміну потім повертається як був);
- поставити перемикач: на один тап одна дія, на наступний інша (запис і стоп, увімкнути й вимкнути);
- надіслати вебхук (POST із жестом, дією, режимом і програмою попереду) у Home Assistant, n8n чи Zapier;
- зробити зони більшими чи меншими повзунком «Розмір зон» (шестерня);
- керувати з «Швидких команд» чи Raycast посиланнями `dotork://on`, `dotork://off`, `dotork://toggle`, `dotork://settings`, `dotork://mode/<id програми>`, `dotork://mode/auto`.

## Встановлення

Потрібен Mac з Apple Silicon і macOS 14 або новіша.

1. Завантаж `Dotork.dmg` і перетягни програму в Applications.
2. Платного сертифіката Apple в Dotork немає, тож macOS перепитає. Відкрий «Системні параметри», «Конфіденційність і безпека», і натисни «Все одно відкрити».
3. У вікні Dotork натисни «Дозволити». Без цього працюють гучність і яскравість, а кути з клавішами ні.
   - macOS 27.3 і новіші: натисни «+», вибери Dotork, потім «Обхід системних захистів» (не «Оберіть програми») і підтвердь попередження.
   - Старіші версії: увімкни Dotork у списку.

Попередження на macOS 27.3 суворі, бо з цим дозволом програма може керувати всім Маком. Dotork натискає клавіші, клацає й рухає вікна, коли ти робиш жест.

Вікно можна закрити, жести працюють далі. Вийти зовсім: шестірня, «Вийти з Dotork».

## Обмеження

- Дотики читаються через закритий фреймворк Apple `MultitouchSupport`, яскравість змінюється через `DisplayServices`. Оновлення macOS може їх зламати.
- Яскравість змінюється лише на вбудованому екрані.
- Перевірено на MacBook Pro з M4 Pro і macOS 27.2. Якщо на іншому Mac щось не так, напиши в [Issues](https://github.com/slavashootit/dotork/issues).
- Сам Dotork ходить в інтернет лише по нову версію на GitHub. Вебхук надсилає на вказану тобою адресу жест, дію, режим і програму, яка зараз попереду.

## Збірка з коду

Потрібні Xcode Command Line Tools.

```bash
./test.sh              # перевірка жестів і режимів
./build.sh             # збирає і ставить /Applications/Dotork.app
scripts/package.sh     # готує dist/Dotork.dmg і dist/Dotork.zip
```

Без сертифіката підпис буде тимчасовий, і після кожної збірки macOS забиратиме дозвіл. Щоб цього не було, створи власний сертифікат для підпису коду й передай його назву: `DOTORK_SIGN_IDENTITY="Назва" ./build.sh`.

Жести описано в `Sources/Core.swift`, дії й режими в `Sources/Config.swift`, світло на екрані в `Sources/Light.swift`.

## English

Dotork turns the edges and corners of a Mac trackpad into controls. Slide along the left edge for brightness and the right one for volume, tap a corner to pause or mute, hold a corner to unfold a fan of up to five actions. Every edge and corner can run a built-in action, your own shortcut or any app, and each app can have its own mode.

Corners also take a double tap, and edges a tap in the middle. A gesture can run a chain of up to five actions, alternate between two, tile the front window, type your text, run a Shortcut or a terminal command, or send a webhook. The Try out button shows what a gesture would do without running it.

[Download](https://github.com/slavashootit/dotork/releases/latest/download/Dotork.dmg) · [Try it on the website](https://slavashootit.github.io/dotork/en/). Needs Apple Silicon and macOS 14 or later. The interface is in English or Ukrainian, following your Mac.

Dotork has no paid Apple certificate: on first launch open System Settings, Privacy & Security, and click Open Anyway. Then click Allow in the Dotork window so that corners can press keys. On macOS 27.3 and later, click “+”, pick Dotork, choose Override System Protections (not Choose Apps) and confirm the warnings; on older versions, switch Dotork on in the list. The warnings are strict because this permission lets an app control the whole Mac. Dotork presses keys, clicks and moves windows when you make a gesture. Touches are read through a private Apple framework, so a macOS update may break it.

## Ліцензія

[MIT](LICENSE). Dotork створено на основі [Rimshot](https://github.com/millerroman/rimshot) від millerroman. Шрифт сайту: [Fixel](https://github.com/MacPaw/Fixel) від MacPaw, ліцензія OFL.
