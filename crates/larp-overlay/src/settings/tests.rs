use super::layout::*;
use super::*;
use crate::Rect;
use crate::text::measure;

const LONGEST: &str = "Дальность текстур, материалы высокого качества";
const LONG_ABOUT: &str = "Множитель расстояния, на котором игра меняет детализацию текстур высокодетализированных \
    материалов, если её не ограничивает что-то ещё. Действие не проверено, часть значений может испортить картинку.";

fn setting(label: &str, control: Control) -> Row {
    Row::Setting(Setting { label: label.into(), control, note: None, quiet: false, icon: "image" })
}

fn choice(value: &str) -> Control {
    Control::Choice { text: value.into(), less: true, more: true }
}

fn hint(keys: &[&str], action: &str) -> KeyHint {
    KeyHint { keys: keys.iter().map(|key| key.to_string()).collect(), action: action.into() }
}

/// A page that scrolls, with every kind of row in it.
fn page() -> SettingsView {
    let mut rows = vec![
        Row::Note("Настройки самой игры, действие не проверено. Часть ничего не меняет.".into()),
        setting("Режим апскейлера", choice("Ультрапроизводительность")),
        setting(LONGEST, choice("Как в игре")),
        setting("Предел кадров", Control::Fixed("60".into())),
        setting("Фокус", Control::Key { text: "CapsLock, Mouse4".into(), listening: false }),
        setting("Сохранить настройки в файл", Control::Action("Нажми Enter".into())),
        Row::Setting(Setting {
            label: "Виньетка при прицеливании".into(),
            control: choice("Вкл"),
            note: Some("ждёт перезапуска".into()),
            quiet: false,
            icon: "crosshair",
        }),
    ];
    rows.extend((0..30).map(|i| setting("Качество теней", choice(&i.to_string()))));
    SettingsView {
        sections: ["Главное", "Картинка", "Управление", "Клавиши", "Опыты"].map(String::from).into(),
        icons: vec!["sliders-horizontal", "image", "gamepad-2", "keyboard", "flask-conical"],
        section: 4,
        rows,
        selected: 1,
        lead: None,
        about: "Игра рисует 640×360 и растягивает до 1920×1080. Чем ниже режим, тем больше FPS.".into(),
        row_keys: vec![hint(&["↑", "↓"], "выбор"), hint(&["←", "→"], "изменить")],
        sheet_keys: vec![hint(&["Tab"], "раздел"), hint(&["F10"], "закрыть")],
    }
}

/// The usual picture.
const PICTURE: Size = USUAL;
const WIDTH: f32 = USUAL.width;

fn list_of(view: &SettingsView) -> List {
    List::new(view, WIDTH, PICTURE.height)
}

fn lead(text: &str, tone: Tone) -> Option<Lead> {
    Some(Lead { text: text.into(), tone })
}

/// The pixels of a picture between two heights, in design units.
fn between(picture: &Picture, scale: f32, top: f32, bottom: f32) -> &[[u8; 3]] {
    let at = |v: f32| (v * scale).round() as usize * picture.width as usize;
    &picture.pixels[at(top)..at(bottom).min(picture.pixels.len())]
}

#[test]
fn it_covers_the_whole_picture_and_keeps_room_for_all() {
    // 16:9, 16:10, 4:3, 21:9, odd sizes, and a window made narrow or low.
    for (width, height) in [
        (1280, 720), (1280, 800), (1024, 768), (1600, 900), (1680, 1050), (1920, 1080), (1920, 1200), (2560, 1080), (2560, 1440),
        (2560, 1600), (3840, 2160), (3840, 2400), (1366, 768), (1337, 741), (1919, 1079), (800, 600), (640, 480), (900, 500),
    ] {
        let scale = super::scale(width, height).unwrap();
        let size = Size::new(width as f32 / scale, height as f32 / scale);
        let picture = page().draw(&Theme::GLASS, scale, size);
        assert_eq!((picture.width, picture.height), (width, height));
        assert!(picture.sheer && picture.panes.is_empty());
        // The game is seen through all of it.
        assert_eq!((picture.pixels[0], picture.alpha[0]), ([0; 3], 204));
        let list = List::new(&page(), size.width, size.height);
        assert!(list.frame.height >= 5.0 * ROW);
        assert!(list.frame.bottom() + 5.0 < about_line(size.height, 0, 3) - LINE / 2.0, "{width}x{height}");
        assert!(list.bar().unwrap().right() < size.width);
    }
}

#[test]
fn the_scale_is_the_smaller_side_s() {
    assert_eq!(super::scale(1280, 720), Some(1.0));
    assert_eq!(super::scale(1920, 1080), Some(1.5));
    // 16:10 has more rows, not larger letters.
    assert_eq!(super::scale(1920, 1200), Some(1.5));
    assert_eq!(super::scale(2560, 1080), Some(1.5));
    // Letters stay legible in a small picture; in a tiny one there is no menu.
    assert_eq!(super::scale(800, 600), Some(0.75));
    assert_eq!(super::scale(200, 700), None);
    assert_eq!(super::scale(1280, 150), None);
    assert_eq!(super::scale(0, 0), None);
}

#[test]
fn selecting_changes_the_two_rows_and_nothing_else() {
    let (theme, scale) = (Theme::GLASS, 1.5);
    // (A section short enough that selecting does not scroll it.)
    let mut short = page();
    short.rows.truncate(6);
    let draw = |selected| SettingsView { selected, ..short.clone() }.draw(&theme, scale, PICTURE);
    let before = draw(4);
    let list = list_of(&short);
    for selected in [1, 2, 3] {
        let after = draw(selected);
        for (i, rect) in list.visible() {
            let same = between(&before, scale, rect.y, rect.bottom()) == between(&after, scale, rect.y, rect.bottom());
            assert_eq!(same, i != 4 && i != selected, "row {i}, selected {selected}");
        }
        assert_eq!(between(&before, scale, 0.0, list.frame.y), between(&after, scale, 0.0, list.frame.y));
        let bottom = list.frame.bottom();
        assert_eq!(between(&before, scale, bottom, 720.0), between(&after, scale, bottom, 720.0));
    }
}

#[test]
fn the_text_moves_nothing_else() {
    let above = |view: SettingsView| {
        let bottom = list_of(&view).frame.bottom();
        between(&view.draw(&Theme::GLASS, 1.0, PICTURE), 1.0, 0.0, bottom).to_vec()
    };
    let plain = above(page());
    for (lead, about) in [
        (None, ""), (None, LONG_ABOUT), (lead("Задано в лаунчере.", Tone::Plain), LONG_ABOUT), (lead(LONG_ABOUT, Tone::Warning), LONG_ABOUT),
    ] {
        let view = SettingsView { lead, about: about.into(), ..page() };
        let lines = super::layout::about(&view, WIDTH);
        let right = lines.iter().map(|line| SIDE + line.rest_x(TEXT) + measure(&line.rest, BODY)).fold(0.0, f32::max);
        assert!(lines.len() <= 3 && help(&view, WIDTH, PICTURE.height).iter().all(|hint| hint.0.x > right));
        assert!(above(view) == plain);
    }
}

#[test]
fn a_long_text_is_cut_after_a_word() {
    let cut = fit_value(LONG_ABOUT);
    assert!(cut.starts_with("Множитель") && cut.ends_with('…') && measure(&cut, NAME) <= 421.0);
    let label = fit_words("Дальность текстур, материалы высокого качества", LABEL, 240.0);
    assert_eq!(label, "Дальность текстур…");
    assert!(value_fits("Ультрапроизводительность") && !value_fits(LONG_ABOUT));
}

#[test]
fn the_sections_stand_in_a_line_with_their_names_whole() {
    let mut view = page();
    for names in [["Главное", "Картинка", "Управление", "Клавиши", "Опыты"], ["Main", "Picture", "Controls", "Keys", "Experimental"]] {
        view.sections = names.map(String::from).into();
        for width in [LEAST.width, WIDTH, 1706.0] {
            let shown = sections(&view, width, PICTURE.height);
            assert!(shown.iter().zip(names).all(|((_, shown), name)| shown == name), "{width}");
            assert!(shown.windows(2).all(|w| w[0].0.right() < w[1].0.x));
            // In the middle, under the help line.
            let dock = dock(&view, width, PICTURE.height);
            assert!((dock.center().x - width / 2.0).abs() < 0.01 && dock.y > foot(PICTURE.height) + CAP_HEIGHT / 2.0);
            assert!(dock.x > 0.0 && dock.bottom() < PICTURE.height);
        }
    }
    view.sections = vec!["Очень длинный раздел с длинным именем".into(); 5];
    assert!(sections(&view, WIDTH, PICTURE.height).iter().all(|(_, name)| name.ends_with('…')));
}

/// The bar says where the list stands, and only one that does not fit needs that.
#[test]
fn a_bar_stands_beside_a_list_that_scrolls() {
    let mut view = page();
    assert!(list_of(&view).bar().is_some());
    view.rows.truncate(5);
    assert!(list_of(&view).bar().is_none());
}

#[test]
fn sentences_get_their_own_lines_and_little_words_do_not_end_one() {
    let lines = |lead: &str, about: &str| {
        let whole = |line: Line| [line.strong, line.rest].join(" ").trim().replace('\u{a0}', " ");
        paragraph(lead, about, 418.0, 3, TEXT).into_iter().map(whole).collect::<Vec<_>>()
    };
    assert_eq!(lines("Файл не записан: диск полон.", "Освободи место и нажми Enter ещё раз."),
        ["Файл не записан: диск полон.", "Освободи место и нажми Enter ещё раз."]);
    assert_eq!(lines("Задано в лаунчере.", "Больше кадров в секунду игра не покажет. С пределом ход ровнее, а карта тише."),
        ["Задано в лаунчере.", "Больше кадров в секунду игра не покажет.", "С пределом ход ровнее, а карта тише."]);
    assert_eq!(lines("", "Яркость тёмных мест. Чем больше число, тем светлее тени."),
        ["Яркость тёмных мест.", "Чем больше число, тем светлее тени."]);
    assert_eq!(lines("", "Частота кадров, которую игра хранит отдельно от ограничения. Использование параметра не обнаружено."),
        ["Частота кадров, которую игра хранит", "отдельно от ограничения.", "Использование параметра не обнаружено."]);
    assert_eq!(lines("", "Запишет это меню и клавиши в файл, чтобы перенести их или отдать другу."),
        ["Запишет это меню и клавиши в файл,", "чтобы перенести их или отдать другу."]);
    assert!(lines("", "").is_empty());
    let cut = lines("", LONG_ABOUT);
    assert_eq!(cut.len(), 3);
    assert!(cut[2].ends_with('…'));
    for line in &cut[..2] {
        assert!(line.split(' ').next_back().unwrap().chars().count() > 2, "{line}");
    }
    // One word wider than the line is cut, not lost.
    assert!(paragraph("", &"а".repeat(200), 700.0, 3, TEXT)[0].rest.ends_with('…'));
}

#[test]
fn a_row_keeps_its_texts_apart_and_cuts_only_the_label() {
    let row = |label: &str, control, note| Setting { label: label.into(), control, note, quiet: false, icon: "image" };
    for width in [LEAST.width, WIDTH] {
        for label in ["HDR", "Виньетка при прицеливании", LONGEST, &LONGEST.repeat(3)] {
            for value in ["1", "Вкл", "Как в игре", "CapsLock, Mouse4", "Ультрапроизводительность"] {
                for note in [None, Some("ждёт перезапуска".to_owned())] {
                    let row = row(label, choice(value), note);
                    for (chosen, style) in [(false, LABEL), (true, NAME)] {
                        let shown = entry(&row, chosen, width);
                        let label_end = SIDE + measure(&shown.label, style);
                        // The text says what the selected row waits for.
                        assert_eq!(shown.note.is_some(), row.note.is_some() && !chosen);
                        let end = shown.note.as_ref().map_or(label_end, |(x, note)| {
                            assert!(*x >= label_end + 7.9 && Some(note) == row.note.as_ref());
                            x + measure(note, SMALL)
                        });
                        assert_eq!(shown.value, value);
                        assert!(end + 9.9 <= shown.less, "{label}, {value}");
                        assert!(shown.less < shown.value_x);
                        assert!((shown.value_x + measure(value, style) - (width - SIDE - 15.0)).abs() < 0.01);
                        assert!(shown.label == label || shown.label.ends_with('…'));
                    }
                }
            }
        }
    }
    let shown = entry(&row("Гамма", choice(&LONGEST.repeat(3)), None), true, WIDTH);
    assert!(shown.value.ends_with('…') && shown.label == "Гамма");
    // What an action says and a value left as it is are said only while selected.
    let said = |row: &Setting| [false, true].map(|chosen| entry(row, chosen, WIDTH).value);
    assert_eq!(said(&row("Сбросить управление", Control::Action("Нажми Enter".into()), None)), ["", "Нажми Enter"]);
    let quiet = Setting { quiet: true, ..row("Качество зеркал", choice("Как в игре"), None) };
    assert_eq!(said(&quiet), ["", "Как в игре"]);
}

#[test]
fn the_keys_of_the_menu_stay_put_whatever_the_keys_of_the_row_are() {
    let mut view = page();
    let help = |view: &SettingsView| super::layout::help(view, WIDTH, PICTURE.height);
    let sheet = help(&view)[..2].to_vec();
    assert_eq!(help(&view).len(), 4);
    assert!((sheet[0].2 + measure(&sheet[0].3, SMALL) - (WIDTH - SIDE)).abs() < 0.01);
    for keys in [vec![], vec![hint(&["↑", "↓"], "выбор"), hint(&["Enter"], "выполнить")], vec![hint(&["Backspace"], "выполнить"); 5]] {
        view.row_keys = keys;
        let help = help(&view);
        assert_eq!(help[..2], sheet[..]);
        // From the right to the left, each apart from the next.
        assert!(help.windows(2).all(|w| w[1].2 + measure(&w[1].3, SMALL) < w[0].0.x));
        assert!(help.iter().all(|hint| hint.0.right() < hint.2));
    }
}

#[test]
fn the_selected_row_is_in_the_middle_but_at_the_ends_of_the_list() {
    let mut view = page();
    let last = view.rows.len() - 1;
    let middle = list_of(&view).frame.y + 4.0 * ROW;
    let mut before = 0.0;
    for selected in 1..=last {
        view.selected = selected;
        let list = list_of(&view);
        assert!(list.most > 0.0 && (0.0..=list.most).contains(&list.scroll) && list.scroll >= before);
        before = list.scroll;
        let rows: Vec<(usize, Rect)> = list.visible().collect();
        // Whole rows, the selected one and its neighbours among them.
        assert!(rows.iter().all(|(_, r)| r.y >= list.frame.y - 0.01 && r.bottom() <= list.frame.bottom() + 0.01));
        for near in [selected - 1, selected, (selected + 1).min(last)] {
            assert!(rows.iter().any(|(n, _)| *n == near), "row {near} beside {selected}");
        }
        let at = rows.iter().find(|(n, _)| *n == selected).unwrap().1.y;
        if list.scroll > 0.0 && list.scroll < list.most {
            assert!((at - middle).abs() < 0.01, "row {selected} at {at}");
        }
    }
    assert_eq!(before, list_of(&view).most);
    // A section that fits does not scroll.
    view.rows.truncate(5);
    view.selected = 4;
    let list = list_of(&view);
    assert_eq!((list.most, list.scroll), (0.0, 0.0));
}

#[test]
fn a_low_picture_has_fewer_rows() {
    let rows = |height: f32| List::new(&page(), WIDTH, height).frame.height / ROW;
    assert_eq!((rows(720.0), rows(800.0), rows(500.0)), (9.0, 10.0, 4.0));
    assert_eq!(JUMP, 8);
    // Even in one too low for it, one row is left.
    assert_eq!(rows(100.0), 1.0);
}

#[test]
fn warning_and_danger_are_seen_only_where_something_is_wrong() {
    let theme = Theme::parse("bg=#000000;warn=#e5b454;danger=#f2695c");
    let seen = |tone: Option<Tone>| {
        let view = SettingsView { lead: tone.and_then(|tone| lead("Файл не записан.", tone)), ..page() };
        let pixels = view.draw(&theme, 1.5, PICTURE).pixels;
        (pixels.contains(&theme.warn.0), pixels.contains(&theme.danger.0))
    };
    assert_eq!(seen(None), (false, false));
    assert_eq!(seen(Some(Tone::Plain)), (false, false));
    assert_eq!(seen(Some(Tone::Warning)), (true, false));
    assert_eq!(seen(Some(Tone::Failure)), (false, true));
}

#[test]
fn while_a_key_is_awaited_only_its_row_is_bright() {
    let (theme, scale) = (Theme::parse("accent=#00ff00;muted=#ffffff"), 1.5);
    let mut view = SettingsView { selected: 4, ..page() };
    let has = |view: &SettingsView, r: Rect, colour: crate::Rgb| {
        let picture = view.draw(&theme, scale, PICTURE);
        let at = |v: f32| (v * scale) as usize;
        let rows = picture.pixels.chunks_exact(picture.width as usize);
        rows.skip(at(r.y)).take(at(r.height)).any(|row| row[at(r.x)..at(r.right())].contains(&colour.0))
    };
    let under = sections(&view, WIDTH, PICTURE.height)[4].0;
    let row = list_of(&view).visible().find(|(i, _)| *i == 4).unwrap().1;
    let lit = |view: &SettingsView| (has(view, under, theme.accent), has(view, row, super::draw::CHOSEN));
    assert_eq!(lit(&view), (true, true));
    if let Row::Setting(s) = &mut view.rows[4] {
        s.control = Control::Key { text: "Нажми клавишу".into(), listening: true };
    }
    assert_eq!(lit(&view), (false, true));
}

/// For the eye: `LARP_TEST_OUT`, a folder.
#[test]
#[ignore = "writes a picture"]
fn picture() {
    let to = std::env::var("LARP_TEST_OUT").unwrap();
    let mut view = SettingsView { section: 0, selected: 5, ..page() };
    let choices = [
        ("Разрешение", "1920×1080"), ("Режим окна", "Без рамки"), ("Предел кадров", "120"), ("Апскейлер", "TENSOR"),
        ("Режим апскейлера", "Ультракачество"), ("Генерация кадров", "3×"), ("Чем дорисовывать", "TENSOR"),
        ("Текстуры", "На уровень ниже"), ("Дальность прорисовки", "70 %"), ("Люди на улицах", "85 %"), ("Машины", "85 %"),
    ];
    view.rows = choices.iter().map(|(name, value)| setting(name, choice(value))).collect();
    view.about = "Дорисовывает кадры между настоящими. Нужен апскейлер.".into();
    let began = std::time::Instant::now();
    let picture = view.draw(&Theme::GLASS, 1.5, Size::new(1280.0, 720.0));
    eprintln!("the menu: {:?}", began.elapsed());
    crate::canvas::write(&picture, &format!("{to}/f10.rgba"));
}

#[test]
fn an_empty_page_is_drawn() {
    let mut view = page();
    view.rows.clear();
    view.sections.clear();
    view.row_keys.clear();
    view.sheet_keys.clear();
    view.selected = 7;
    assert_eq!(view.draw(&Theme::GLASS, 1.0, PICTURE).height, 720);
}

#[test]
fn every_icon_lies_on_its_grid_and_is_drawn() {
    let ground = Theme::GLASS.bg;
    for (name, lines) in crate::icons::ICONS {
        assert!(lines.iter().flat_map(|line| line.iter()).flatten().all(|v| (0..=240).contains(v)), "{name}");
        let mut canvas = crate::Canvas::new(Size::new(24.0, 24.0), 2.0, ground);
        crate::icons::draw(&mut canvas, name, crate::Point::new(12.0, 12.0), 24.0, Theme::GLASS.fg);
        assert!(canvas.finish(0.0).pixels.iter().filter(|pixel| **pixel != ground.0).count() > 60, "{name}");
    }
}
