# Взаимодействие Dialog с плагином

[English](DIALOG_PLUGIN.md) | **Русский**

> **Роль документа:** контракт модального диалогового окна (декларативный UI).  
> **Серия:** [UI_PRIMITIVES.ru.md](UI_PRIMITIVES.ru.md).  
> **Контекст:** [SDS.ru.md](SDS.ru.md) §6.2, [ARCHITECTURE.ru.md](ARCHITECTURE.ru.md) §6; дочерние примитивы: [INPUT_PLUGIN.ru.md](INPUT_PLUGIN.ru.md), [STATUS_PLUGIN.ru.md](STATUS_PLUGIN.ru.md).

---

## Статус реализации

| Слой | Состояние |
|---|---|
| **Сейчас** | In-process: `TDialogHost` + `uDialogJson` + builders `uDialogTypes`. JSON-декларация и values snapshot уже совпадают с будущим cdecl-швом. |
| **DLL stage (цель)** | Экспорты `mtn_dialog_*` / `mtn_plugin_handle_event` (см. §9). Семантика JSON и command-callback не меняется. |

Код: `src/Core/uDialogHost.pas`, `uDialogTypes.pas`, `uDialogJson.pas`. Потребители: Dual Panel, Viewer/Editor (через Host window).

---

## 1. Область и роли

Dialog – контейнер, который Host собирает из декларации (JSON или Pascal-builder). Дочерние контролы – примитивы ядра.

```text
TDialogHost
├── TDialogDeclaration (version, title, width, height, flat controls[])
├── Focus chain / layout (v1 flow | v2 absolute cell boxes)
├── TDialogCommandEvent(controlId, valuesJson)
└── IThemeRenderer (frame, buttons, checkbox, list colors)
```

| Участник | Ответственность |
|---|---|
| **Host (`TDialogHost`)** | Парсинг/build, focus, modal overlay, отрисовка, Enter/Esc/клики → command. |
| **Вызывающий код / будущий плагин** | Декларация layout, начальные значения, реакция на `command` (id + values). В **2.0** – явные `col`/`row`/`width`/`height` контролов. |
| **IThemeRenderer** | `DrawDialogFrame` (white body / black text), `DrawButton`, `DrawCheckBox`, `ResolveDialogRowColors`. MDI windows still use `DrawWindowFrame`. |

Плагин **не** создаёт виджеты императивно и не позиционирует пиксели – только cell-декларация и данные.

---

## 2. Жизненный цикл (сейчас)

```mermaid
sequenceDiagram
    participant Caller as Caller / Window
    participant Host as TDialogHost

    Caller->>Host: Open(decl) / OpenJson(json)
    Host->>Host: Layout, focus first control
    loop пока Visible
        User->>Host: key / click
        Host->>Caller: OnCommand(controlId, valuesJson)
        Note over Caller: Close() или SetStatus / оставить открытым
    end
    Caller->>Host: Close()
```

| Этап | Действие |
|---|---|
| **declare** | Caller отдаёт `TDialogDeclaration` или JSON. |
| **build** | Host копирует controls, clamp size (width ≥ 28, height ≥ 6), focus на первый focusable. |
| **interact** | Только `command` (кнопка / Enter / Esc / Y-N / клик). Событий `change` / `close_query` сейчас нет. |
| **close** | Caller вызывает `Close` после обработки команды (или Host остаётся открытым – например Find + Status). |

DLL-версия добавит `dialog_get_declaration` / `dialog_opened` / `closed` / `ResultCode` – см. §9.

---

## 3. In-process API

```pascal
type
  TDialogCommandEvent = reference to procedure(
    const AControlId: string; const AValuesJson: string);

procedure Open(const ADecl: TDialogDeclaration; AOnCommand: TDialogCommandEvent);
function OpenJson(const ADeclJson: string; AOnCommand: TDialogCommandEvent): Boolean;
procedure Close;
function Visible: Boolean;

function GetValuesJson: string;
function GetInputValue(const AId: string): string;
function GetCheckbox(const AId: string): Boolean;
function GetListSelectedIndex(const AId: string): Integer;
function GetListSelectedText(const AId: string): string;
procedure SetStatus(const AId, AText: string);

procedure Draw(...);
function HandleInput(...): Boolean;
function HandleClick(ALocalCol, ALocalRow: Integer): Boolean;
```

JSON ↔ модель: `TryParseDialogJson` / `DeclarationToJson` (`uDialogJson`).

### 3.1. Пример декларации (protocol 1.0)

```json
{
  "type": "dialog",
  "version": "1.0",
  "title": "Find file",
  "width": 58,
  "height": 15,
  "children": [
    { "type": "label", "text": "A file mask or several file masks:" },
    { "type": "input", "id": "search_mask", "value": "*.*" },
    { "type": "checkbox", "id": "search_subdirs", "text": "Search in subfolders", "checked": true },
    { "type": "status", "id": "search_status", "text": "" },
    {
      "type": "button_row",
      "children": [
        { "type": "button", "id": "btn_start", "text": "Find", "default": true },
        { "type": "button", "id": "btn_cancel", "text": "Cancel", "cancel": true }
      ]
    }
  ]
}
```

Пример с `list` (Copy/Move):

```json
{
  "type": "list",
  "id": "job_existing",
  "selected": 0,
  "items": ["Ask", "Overwrite", "Skip"]
}
```

### 3.1a. Пример декларации (protocol 2.0)

В **2.0** Host не делает flow-layout и не подгоняет высоту окна под контролы: только рисует каждый контрол в заданном box. Координаты – относительно **client area** внутри рамки (`(0,0)` = первая ячейка внутри border).

```json
{
  "type": "dialog",
  "version": "2.0",
  "title": "Find file",
  "width": 58,
  "height": 8,
  "children": [
    { "type": "label", "text": "Mask:", "col": 1, "row": 0, "width": 8, "height": 1 },
    { "type": "input", "id": "search_mask", "value": "*.*", "col": 10, "row": 0, "width": 44, "height": 1 },
    { "type": "checkbox", "id": "search_subdirs", "text": "Subfolders", "checked": true,
      "col": 1, "row": 2, "width": 20, "height": 1 },
    { "type": "button", "id": "btn_start", "text": "Find", "default": true,
      "col": 20, "row": 4, "width": 12, "height": 1 },
    { "type": "button", "id": "btn_cancel", "text": "Cancel", "cancel": true,
      "col": 34, "row": 4, "width": 12, "height": 1 }
  ]
}
```

**Ряд кнопок** (нижний ряд `button`) во всех встроенных диалогах раскладывается одинаково; `TestDialogButtonLayout` проверяет это на каждом ресурсе `DIALOG_*` на английском и русском:
- над рядом – ровно одна пустая строка;
- под рядом – только строка тени (`▀`) и рамка, то есть `row` кнопок = `height - 4`;
- слева от первой кнопки и справа от тени (`▄`) последней – хотя бы одна пустая клетка до рамки: `col` ≥ 1 и `col + width + 1` ≤ `width диалога - 3`.

Во встроенных и плагинных диалогах действуют следующие правила оформления:

- Для диалога с фиксированным размером внешний размер вместе с рамкой – не более 78 столбцов × 24 строк, в том числе после подгонки под перевод. Адаптивный диалог, например окно справочной системы, может при необходимости превышать 78 × 24 клетки и пересчитывает размеры при изменении размеров окна приложения, чтобы помещаться в его доступной области.
- Сразу под каждой группой кнопок, включая промежуточные ряды, оставляется пустая строка внутри рамки для тени. Другие элементы на этой строке не размещаются.
- Между двумя горизонтальными разделителями должна быть хотя бы одна строка с содержимым. Пустые строки между разделителями не считаются содержимым.

Кнопка ниже клиентской области не рисуется вовсе (Host пропускает контролы на рамке).

**Подписи и поля** (`TestDialogAlignment`, тоже на каждом ресурсе на английском и русском): контролы не перекрываются и не выходят за рамку; подписи не обрезаны (текст метки помещается в её box, у кнопки / флажка / переключателя – подпись и скобки); между текстом метки и полем справа – хотя бы одна пустая клетка; строки, чьи метки начинаются в одной колонке, начинают поля тоже в одной колонке. Контрол во всю ширину с `col` 1 – шириной `width - 4`, с клеткой отступа справа, как слева.

**Смена языка** (`FitDialogToTranslatedText`, для не-`en`): контролы одной колонки остаются в одной колонке; выросшая подпись отодвигает только колонку своего соседа справа по строке, сохраняя авторский зазор (колонки разных строк друг друга не толкают); строка без соседей справа растёт на месте; отодвинутое поле сужается, только если иначе не помещается (не уже 8 клеток и своего самого длинного пункта); контрол, доходивший до правого края, растягивается и сохраняет свой отступ. Кнопки в сдвигах колонок не участвуют: ряд кнопок растёт по подписям, сохраняет промежутки и центрируется вместе с тенью. Диалог только расширяется.

Синонимы геометрии: `x`/`y`/`w`/`h` ≡ `col`/`row`/`width`/`height`. Если `width`/`height` = 0 или отсутствуют – Host подставляет default по kind (кнопка по тексту, list/radio_group по числу строк, input – до правого края client).

### 3.2. Поля корня

| Поле | Сейчас |
|---|---|
| `type` | `"dialog"` (опционально для корня) |
| `version` | `"1.0"` (default) или `"2.0"` |
| `title` | string |
| `width` / `height` | размер окна в cell; **1.0**: clamp ≥ 28 / ≥ 6; **2.0**: как в декларации (только clamp к экрану) |
| `autoLayout` | `false` отключает автоматический подбор: ширина диалога и колонки контролов берутся как записаны (без расширения под подписи и перевод, без сдвига полей и перецентровки кнопок). По умолчанию включён; действует только в **2.0** |
| `children` | массив контролов (предпочтительно) |
| `controls` | плоский fallback, если нет `children` |
| `modal` | **игнорируется** парсером (оверлей всегда модален на уровне Host) |

| `version` | Layout |
|---|---|
| `"1.0"` | Последовательный flow: Host размещает контролы сверху вниз; кнопки в ряд с wrap. Геометрия контролов игнорируется. |
| `"2.0"` | Абсолютный layout: каждый контрол – `col`/`row`/`width`/`height`; Host только отрисовывает в box. |

`button_row` и вложенный `dialog` – только контейнеры: дети flatten в плоский `Controls[]` (в 2.0 у контейнера нет своей геометрии – задавайте box у детей).

### 3.3. Дочерние типы (сейчас)

| `type` | Поведение |
|---|---|
| `label` | Статический текст; без `id` в values. `"accent": true` рисует его жирным акцентным цветом (значения, которые вводит подпись рядом). `"hint_area": true` делает подпись областью описания: она показывает `hint` элемента, на котором фокус, с переносом по ширине подписи. `"group": true` рисует подпись рамкой с текстом в заголовке; элементы группы лежат внутри её области |
| `input` | [INPUT_PLUGIN.ru.md](INPUT_PLUGIN.ru.md) / `TInputLine`; поля `id`, `value`, `password` (`true` – вместо введённых символов рисуются звёздочки, копирование из поля заблокировано; в ответе плагину значение приходит как набрано), `hotkey` (`true` – поле захвата клавиш: нажатое сочетание записывается в значение текстом вида `Ctrl+Shift+F5`, Backspace и Delete очищают поле, Tab, Enter и Esc работают как в диалоге; формат тот же, что понимает `SendKey`), `multi` (вместе с `hotkey`: поле хранит несколько сочетаний через `; ` – нажатое добавляется, Backspace убирает последнее, Delete очищает поле) |
| `checkbox` | `id`, `text`, `checked`; Space / клик переключает |
| `radio` / `radiobox` | `id`, `group`, `text`, `checked`; взаимное исключение внутри `group`; Space / клик выбирает |
| `radio_group` / `radiogroup` | `id`, `text` (подпись), `items[]` или `children` из `radio`, `selected`, опционально `item_ids[]`; Up/Down / клик; в values – id пункта или текст |
| `button` | `id`, `text`, `default`, `cancel` → command |
| `button_row` | Группа кнопок в одну строку (дети flatten) |
| `separator` | Горизонтальная линия (`MakeHRule`): `row`, `col` 0 и `width` во всю клиентскую ширину. Такая линия смыкается с рамкой диалога – `╟─╢` у двойной рамки, `├─┤` у одинарной, `+-+` у ASCII-темы (`TDialogHost.JoinSeparatorsToFrame`); при расширении диалога под перевод растягивается вместе с ним. Не входит в values. |
| `status` | Однострочный `text` по `id`; обновление через `SetStatus`. Не входит в values. Сегменты STATUS_PLUGIN – вне текущего Dialog. |
| `list` | `id`, `items[]`, `selected` (index); стрелки / клик по строке; в values – **текст** выбранного item. `"frame": true` обводит список одинарной рамкой на одну ячейку вокруг его области. `"keycommands": true` отдаёт владельцу диалога Пробел (команда `toggle`), Delete (`delete`), F2 / F4 / F5 (`f2` / `f4` / `f5`) и Ctrl+Вверх / Ctrl+Вниз (команды `up` и `down`) вместо кнопок, пока список в фокусе; обычные стрелки по-прежнему двигают выбор |
| `dropdown` / `dropdownlist` / `combo` | `id`, `items[]`, `selected`; свёрнутый combo (текст + `↓`); Space / Alt+Down / F4 / клик открывают popup; Esc закрывает без смены; в values – **текст** |
| `tabs` / `tab_strip` | Полоса вкладок: `id`, `items[]` (заголовки), `selected` (индекс показанной страницы, с 0). Занимает одну строку, обычно сверху (`row` 0, `width` – вся клиентская область). Остальные элементы относятся к странице через `"tab": N` (с 0); элемент без `tab` виден на всех страницах. Элементы других страниц не получают прямоугольника и не участвуют в фокусе и прокрутке. Заголовки переводятся через `<id>_items`. `vertical` (`true`) рисует полосу столбцом, по заголовку в строке; Вверх / Вниз переключают страницы вместо Влево / Вправо. В values нет. |

Не реализовано: `panel` (см. [PANEL_PLUGIN.ru.md](PANEL_PLUGIN.ru.md) отдельно), произвольный `set_control_json` кроме `SetStatus`.

У любого элемента может быть `"hint": "текст"` – описание, которое показывает подпись `hint_area`, пока на элементе фокус. При наличии `id` текст переводится через `<id>_hint`.

### 3.4. Values snapshot

`GetValuesJson` / аргумент `AValuesJson` в callback:

```json
{
  "search_mask": "*.pas",
  "search_subdirs": true,
  "job_existing": "Ask"
}
```

| Kind | В snapshot |
|---|---|
| `input` | string |
| `checkbox` | bool |
| `list` | selected **text** (не index) |
| `dropdown` | selected **text** (не index); индекс – `GetListSelectedIndex` |
| `radio_group` | selected **item id** (если задан `item_ids` / id у children), иначе text |
| `radio` | один ключ на `group` → id (или text) выбранного radio |
| `label` / `separator` / `button` / `status` / `tabs` | нет |

---

### 3.5. Стандартные настройки плагина

В `ShowDialog` можно передать запрос `standard-dialog` с видом `checkbox-settings`. Поле `options` содержит от 1 до 15 флажков в порядке отображения. Для каждого обязательны непустые `id` и `text`, а также логическое значение `checked`. Идентификаторы должны быть уникальны без учёта регистра. `ok` и `cancel` зарезервированы для кнопок.

```json
{
  "type": "standard-dialog",
  "kind": "checkbox-settings",
  "title": "Preview settings",
  "description": "Select options:",
  "options": [
    {
      "id": "showPreview",
      "text": "&Show preview",
      "checked": true
    }
  ]
}
```

`title`, `description`, `okText` и `cancelText` необязательны. Без подписей кнопок используются переводы приложения. Ответ приходит через обычный callback `ShowDialog` с командой `ok` или `cancel` и логическими значениями по идентификаторам флажков. Плагин решает, когда сохранить значения. Обёртка Delphi SDK – `ShowCheckboxSettings`. Готовые декларации JSON и имена файлов по-прежнему принимаются.

Стандартный запрос вида `confirmation` принимает непустое сообщение `message`. Необязательные поля – `title`, `detail` (дополнительная строка), `okText`, `cancelText` и логическое `warning`. Необязательный массив `details` имеет приоритет над `detail` и отображает каждый элемент отдельной строкой. При `cancelDefault: true` кнопкой по умолчанию становится отмена. Обёртка Delphi SDK для одной дополнительной строки – `ShowConfirmation`. Обработчик получает команду `ok` или `cancel`.

Для компактного подтверждения передайте `lines` – массив из не более чем шести строк. Пустые строки сохраняются, в том числе в начале. При пустом массиве отображаются только кнопки. `lines` имеет приоритет над полями `message`, `detail` и `details`.

Стандартный запрос вида `text-input` требует непустой `id` поля без пробелов по краям. Идентификаторы `prompt`, `ok` и `cancel` зарезервированы без учёта регистра. Необязательные поля – `title`, `prompt` (до шести строк с разделителями LF или CRLF), `value` (начальный текст), `okText` и `cancelText`. Необязательное `detail` добавляет строку под полем ввода. Поле `layout` со значением `compact` даёт поле шириной 12 ячеек для коротких значений, например режима доступа. Необязательное целое `minFieldWidth` задаёт минимальную ширину поля в ячейках, до 96. Текст поля передаётся в снимке значений под указанным идентификатором. Обёртка Delphi SDK – `ShowTextInput`.

Стандартный запрос вида `result-list` принимает массив строк `items` и необязательные тексты `title` и `status`. Прокручиваемый список имеет идентификатор `lines` и открывается на первой строке. Кнопка `close` выполняет действие по умолчанию и закрывает окно по Esc. Её подпись задаёт `closeText`. Непустые `copyText` и `saveText` добавляют команды `copy` и `save`, которые обрабатывает плагин. Обёртка Delphi SDK – `ShowResultList`.

Стандартный запрос вида `message` принимает `title`, `message` (первую строку), `detail` (вторую строку) и `okText` (подпись кнопки). Enter и Esc закрывают диалог с командой `ok`.

Для компактного сообщения вместо `message` и `detail` передайте `lines` – массив из одной–шести строк. Необязательные поля `width` и `textWidth` задают ширину рамки (от 24 до 78, по умолчанию 46) и текста (от 1 до `width - 5`, по умолчанию `width - 6`).

Стандартный запрос вида `list-choice` принимает массив строк `items` и непустой `id` без пробелов по краям. Идентификаторы `ok` и `cancel` зарезервированы без учёта регистра. Необязательные поля – `title`, `prompt` (одна строка над списком), `selected` (начальный индекс с нуля), `rows` (от 1 до 12 видимых строк, при 0 или отсутствии поля высота зависит от числа элементов), `okText` и `cancelText`. Выбранная строка передаётся в снимке значений под указанным идентификатором. Обёртка Delphi SDK – `ShowListChoice`.

Стандартный запрос вида `secret-input` принимает `title`, `prompt`, `okText` и `cancelText`. Маскированное поле `secret` изначально пустое и не ведёт историю ввода. Непустое `saveText` добавляет флажок `save`, изначально снятый. Плагин определяет, доступно ли сохранение, и сам сохраняет данные после подтверждения.

Стандартный запрос вида `fingerprint-confirmation` принимает непустой `fingerprint` и массив `details` из одной или двух строк. Дополнительные поля – `title`, `message` (первая строка), `fingerprintLabel`, `trustText` и `cancelText`. Поле отпечатка имеет идентификатор `fp`, его содержимое можно скопировать. Кнопки передают команды `trust` и `cancel`. Отмена срабатывает по умолчанию и по Esc. Решение о доверии показанному отпечатку обрабатывает плагин.

Стандартный запрос вида `certificate-confirmation` принимает массив `details` из двух строк для ошибки сертификата и подсказки. Дополнительные поля – `title`, `message` (первая строка), `trustText` и `cancelText`. Кнопки передают команды `trust` и `cancel`. Отмена срабатывает по умолчанию и по Esc.

Стандартный запрос вида `input-form` принимает один или два объекта в массиве `fields` в порядке отображения. Каждому полю нужен непустой `id` без пробелов по краям. Идентификаторы должны быть уникальны без учёта регистра, а `status`, `ok` и `cancel` зарезервированы. Необязательные свойства поля – `prompt`, `value` и `history` (имя истории ввода). Необязательные свойства запроса – `title`, `status` (строка под полями), `okText` и `cancelText`. Плагин получает команду `ok` или `cancel` и значения полей под их идентификаторами.

Стандартный запрос вида `hotkey-input` захватывает одно сочетание клавиш. Поля запроса – `title`, `prompt`, `value` (начальное сочетание), `hint` (строка под полем), `okText` и `cancelText`. Кнопки передают команды `ok` или `cancel`. Сочетание передаётся в снимке значений под идентификатором `key`.

Стандартный запрос вида `dropdown-choice` принимает непустой массив строк `items` и непустой `id` поля без пробелов по краям. Идентификаторы `ok` и `cancel` зарезервированы без учёта регистра. Необязательные поля – `title`, `prompt`, `selected` (начальный индекс с нуля), `okText` и `cancelText`. Обработчик получает команду `ok` или `cancel` и выбранную строку под идентификатором поля. Обёртка Delphi SDK – `ShowDropDownChoice`.

## 4. Команды и ввод (сейчас)

Единственное событие: `TDialogCommandEvent(controlId, valuesJson)`.

| Действие | `controlId` |
|---|---|
| Кнопка (Space / клик / Enter на focused button) | `id` кнопки |
| Enter (не на кнопке) | `default`, иначе `ok`/`yes`, иначе первая не-cancel; list-only → `"ok"` |
| Esc / `[x]` / клик снаружи рамки | `cancel`-кнопка, иначе `"cancel"` |
| `Y` / `N` | `yes`/`ok` или `no` (если такие кнопки есть) |

Caller обычно закрывает диалог в handler; Host сам `Close` не вызывает.

### Клавиатура / мышь (кратко)

- Tab / Shift+Tab – focus chain (input, checkbox, radio, radio_group, button, list, dropdown).
- Вкладки: Ctrl+PgDn / Ctrl+Tab – следующая страница, Ctrl+PgUp / Ctrl+Shift+Tab – предыдущая (по кругу); Влево/Вправо на полосе в фокусе; клик по заголовку. Tab / Shift+Tab обходят только элементы показанной страницы (и полосу). Горячая буква или `FocusControlById` элемента другой страницы сначала открывает эту страницу.
- List / RadioGroup / DropDown (closed): Up/Down/Home/End.
- DropDown: Space / Alt+Down / F4 / клик – открыть popup; Enter/клик по item – выбрать; Esc – свернуть.
- Radio: Space / клик выбирает в группе.
- Горячая буква: в `text` кнопки, флажка и переключателя `&` помечает следующую букву (`"&Skip"`, `"Пере&именовать"`), `&&` – сам символ `&`. Буква рисуется цветом темы (у фокусного контрола в тёмных темах и везде в высококонтрастной – подчёркиванием), `&` места не занимает. Нажатие буквы – когда фокус не в поле ввода, иначе с Alt – нажимает кнопку, переключает флажок или выбирает переключатель; сначала ищется набранная буква, затем та же клавиша в другой раскладке (ЙЦУКЕН ↔ QWERTY), затем физическая клавиша. Надпись без `&` горячей буквы не имеет. Во встроенных диалогах буква есть у каждого такого контрола, кроме кнопок Enter (`default`) и Esc (`cancel`), и не повторяется внутри диалога – `TestDialogMnemonics` проверяет это на английском и русском.
- Input: делегируется `InputLineHandleInput`; Submit → accept, Cancel → `cancel`.
- Dual Panel: при видимом диалоге Enter может вызывать handler напрямую (`ok` / `btn_start`), минуя `FireDefault` – см. `TDualPanelWindow`; нажатие кнопки при этом показывается через `TDialogHost.PressButtonThen`.

**Нажатие кнопки.** Нажатая кнопка рисуется сдвинутой на клетку вправо, без тени. Мышь: на нажатии кнопка захватывается, команда выполняется при отпускании над той же кнопкой (увод указателя отжимает кнопку, отпускание вне её ничего не делает). Enter и Space: кнопка нажата, пока клавиша не отпущена (главная форма выставляет `GDialogPressHoldKey` на время обработки клавиши и вызывает `DialogButtonKeyUp` при отпускании), команда – при отпускании; Esc или щелчок в это время поднимают кнопку без команды (`CancelDialogButtonPress`), остальные клавиши игнорируются. Горячая буква и `Y`/`N`: кнопка нажата `cDialogButtonPressMs` (100 мс), затем команда; следующая клавиша или щелчок сначала выполняет отложенную команду (`FlushDialogButtonPress`). Esc без удерживаемой кнопки – сразу, без нажатия. Таймер и захват мыши подключает главная форма (`GDialogButtonPressStart`); без него (тесты, DialogDesigner) команды выполняются сразу. Владелец, которому после команды нужно что-то доделать (закрытие консоли по `PendingClose`), подписывается на `OnDeferredCommand`.

---

## 5. Host builders (`uDialogTypes`)

Layout source of truth: `src/dialogs/*.json` embedded as **RCDATA** via `MTN2.rc`
(`DIALOG_HELP`, `DIALOG_SEARCH`, …). Loaded by `uDialogResources.TryLoadDialogResource`.

Pascal `Build*` functions: load RCDATA → patch runtime fields (title, values, flags);
if the resource is missing, fall back to an in-code layout (used by ExportDialogJson).

| Builder / resource | JSON file | Назначение |
|---|---|---|
| `BuildConfirmDialog` / `DIALOG_CONFIRM` | `confirm.json` | OK / Cancel |
| `BuildHelpDialog` / `DIALOG_HELP` | `help.json` | Справка |
| `BuildInputDialog` / `DIALOG_INPUT` | `input.json` | MkDir / Rename (`name`) |
| `BuildAskSaveDialog` / `DIALOG_ASKSAVE` | `asksave.json` | Yes / No / Cancel |
| `BuildSearchDialog` / `DIALOG_SEARCH` | `search.json` | Alt+F7 Find |
| `BuildCopyMoveDialog` / `DIALOG_COPYMOVE` | `copymove.json` | F5/F6 |
| `BuildGotoLineDialog` / `DIALOG_GOTOLINE` | `gotoline.json` | Viewer/Editor |
| `BuildEncodingDialog` / `DIALOG_ENCODING` | `encoding.json` | Code page list |
| `BuildReplaceDialog` / `DIALOG_REPLACE` | `replace.json` | Replace / All / Cancel |
| `BuildWorkspaceLibraryDialog` / `DIALOG_WORKSPACES` | `workspaces.json` | Библиотека снимков `ws:///` (`Ctrl+Shift+D`) |
| `BuildFileDiffDialog` / `DIALOG_FILEDIFF` | `filediff.json` | Построчный diff Compare Files (`Ctrl+Alt+C`) |

Полный набор – **28** `DIALOG_*` в `src/MTN2Resource.rc` (hotlist, color coding, dirsync, filediff, theme, …). Runtime грузит **только RCDATA**; `src/dialogs/*.json` на диске не читаются. После правки JSON нужен `brcc32` (`src/build.ps1`). Канонический exe – `bin\MTN2.exe`.

JSON-файлы – UTF-8. Строковые литералы в `.pas` – кодовая страница компилятора (обычно Windows-1251): типографское тире в заголовке – `#$2014`, не символ `—` в кавычках (иначе в UI `вЂ"`).

Dual Panel chrome: `TDialogHost.ChromeContext` для списка даёт `fbcDialogList`; `ResolveChromeContext` мапит `THostDialogKind` на отдельные контексты F-bar (`fbcWorkspaceLibrary`, `fbcFolderHotlist`, `fbcColorCoding`, …). Видимый stub рисуется **поверх** диалога (`DispatchDrawOverlays`: dialog → stub → F9 submenu) и перехватывает ввод/клик раньше списка.

Edit layout with **Dialog Designer** (`tools/DialogDesigner`). Re-export from builders:
`tools/ExportDialogJson` → `src/dialogs/*.json`, then rebuild MTN2 (brcc32 packs RCDATA).

Фабрики контролов: `MakeLabel`, `MakeInput`, `MakeCheckbox`, `MakeRadio`,
`MakeRadioGroup`, `MakeButton`, `MakeStatus`, `MakeList`.

---

## 6. Владение состоянием

| Состояние | Владелец |
|---|---|
| Дерево контролов, focus, list selection mirror | **Host** |
| Декларация, семантика команд, валидация | **Caller / плагин** |
| Values во время ввода | **Host** (snapshot на command) |

Динамика сейчас: `SetStatus`. Полный `set_control_json` / пересборка – в DLL-версии.

---

## 7. Потоки

* Декларация и values – UI-поток, без I/O.
* Долгая работа по кнопке (поиск, copy job) – Jobs; диалог может оставаться открытым, Status – через `SetStatus` + invalidate.

---

## 8. Инварианты

1. Плагин не вызывает Canvas и не задаёт координаты в пикселях – только cell-геометрию в декларации (`width`/`height` окна; в **2.0** ещё `col`/`row`/`width`/`height` контролов).
2. Dialog блокирует ввод нижележащим окнам на уровне Host (не OS message-box).
3. Кнопки `default` / `cancel` обрабатывает Host (Enter/Esc) → `command`.
4. Вложенные примитивы подчиняются своим контрактам серии.
5. `list` в values отдаёт текст item; индекс – через `GetListSelectedIndex` у Host.
6. В **2.0** Host не пересчитывает размер окна по содержимому и не делает flow-layout.

---

## 9. Целевой cdecl API (DLL stage)

Ещё не экспортируется. Сохраняется для будущего шва без смены JSON:

```pascal
procedure mtn_dialog_get_declaration(WindowId: Integer;
  OutBuffer: PAnsiChar; MaxLen: Integer); cdecl;

function mtn_dialog_open(WindowId: Integer; Modal: Integer): Integer; cdecl;

procedure mtn_dialog_close(WindowId: Integer; ResultCode: Integer); cdecl;

procedure mtn_dialog_get_values_json(WindowId: Integer;
  OutBuffer: PAnsiChar; MaxLen: Integer); cdecl;

procedure mtn_dialog_set_control_json(WindowId: Integer;
  const ControlId: PAnsiChar; const Json: PAnsiChar); cdecl;

procedure mtn_plugin_handle_event(WindowId: Integer; EventType: Integer;
  Param1: Integer; Param2: Integer); cdecl;

procedure mtn_host_invalidate(WindowId: Integer); cdecl;
procedure mtn_host_close_dialog(WindowId: Integer; ResultCode: Integer); cdecl;
```

### Планируемые EventType

| EventType | Имя | Сейчас |
|---|---|---|
| 60 | `command` | Да (через callback, не cdecl) |
| 61 | `change` | Нет |
| 62 | `close_query` | Нет (Esc сразу cancel) |
| 63 | `closed` | Нет |

Payload command (цель):

```json
{ "control_id": "btn_start", "values": { "search_mask": "*.pas" } }
```

### ResultCode (цель)

| ResultCode | Значение |
|---|---|
| 0 | `ok` / default accept |
| 1 | `cancel` |
| ≥ 100 | custom |

Сейчас закрытие идентифицируется строковым `controlId` (`ok`, `cancel`, `btn_start`, …), не числовым ResultCode.
