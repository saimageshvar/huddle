# The Notion look

The pictures here are the target. They are drawn at 1180 x 760 (`s2` at 1000 x 560, `s11` at 900 x 700). The words in them are samples.

| Picture | Shows |
|---|---|
| `a_language` | Rules, option states, colours, type, small parts |
| `b_features` | Where each feature lives |
| `c_chat` | Three chat styles; **Bolder** (solid blue) was chosen |
| `s1_question`, `s13_dark` | The usual screen, light and dark |
| `s2_choose_any` | Smallest window, choose any |
| `s3_preview` | Preview open, an answer that conflicts |
| `s4_weigh`, `s5_council` | Results in the side peek |
| `s6_map` | A result in the centre peek |
| `s7_review`, `s9_sendback` | Before sending; sending back |
| `s8_chat` | Bigger chat with the slash menu |
| `s10_agents`, `s11_labs`, `s12_empty` | Agents opened, Labs, nothing waiting |
| `s14_typing` | Own answer, suggested note, a reply being written |

## Rules

1. Only state gets a fill: picked, being edited, or a warning. The rest sits on the page.
2. Never a box inside a box. Inside something filled, use plain text, an icon or a tag. The one exception is the own-answer field.
3. Controls show on hover, keyboard focus or pick. Numbers, answers and Next never hide.
4. The question never moves. Long results open in a peek, not between the options.
5. One meaning per colour, always with an icon, word or shape too.
6. No borders and no divider lines, except hairlines in tables. Panes differ by background: `T.page` for the question, `T.side` for the strip, the assistant and side peeks.
7. The note is one box across the question, like the chat box: text on top, How sure, Draft and Next in one row under it. It grows with the text to 200, then scrolls and offers an arrow to open further. The pictures here still show the older one-line note.

## Measures

- Spacing 4, 8, 12, 16, 28. Corners: 4 tag, 6 button, 8 row, 12 peek and bubble.
- Type, as size/line: 22/29 page title, 18/24 peek title, 16/22 title in a narrow column, 14/21 option names and body, 13/19 descriptions, 12/18 links and meta, 11/16 smallest.
- Icons: SF Symbols, outline, 13 to 16. Motion: a short fade with `Motion.quick`.

## Where it is in code

- `App/Theme.swift`: colours `T`, pale fills with their text `Tint`, text sizes `.type(.body)`, `.floating()` for shadows.
- `App/Parts.swift`: `Tag`, `PrimaryButton`, `OutlineButton` (grey fill), `TextButton`, `LinkButton`, `ToolButton`, `IconButton`, `Callout`, `Disclosure`, `Marker`, `Segments`, `SmallSwitch`, `Toast`.
- `App/Peek.swift`: `call.openPeek(i, "LabId")` opens a lab's `.peek` view beside the question, or in the middle with `centre: true`.

## Checking

`HUDDLE_SHOTS=<dir> sh test.sh Look` in `gui` draws every screen here with the same words, under the same file names.
