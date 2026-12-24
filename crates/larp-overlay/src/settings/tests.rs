use super::layout::*;
use super::*;
use crate::{Rect, Rgb};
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

/// A picture of 1280 x 720.
const PICTURE: f32 = 720.0;

fn lead(text: &str, tone: Tone) -> Option<Lead> {
    Some(Lead { text: text.into(), tone })
}

/// The pixels of a picture between two heights, in design units.
fn between(picture: &Picture, scale: f32, top: f32, bottom: f32) -> &[[u8; 3]] {
    let at = |v: f32| (v * scale).round() as usize * picture.width as usize;
    &picture.pixels[at(top)..at(bottom).min(picture.pixels.len())]
}

#[test]
fn both_panes_leave_room_around_them_and_lie_on_glass() {
    // 16:9, 16:10, 4:3, 21:9, odd sizes, and a window made narrow or low.
    for (width, height) in [
        (1280, 720), (1280, 800), (1024, 768), (1600, 900), (1680, 1050), (1920, 1080), (1920, 1200), (2560, 1080), (2560, 1440),
        (2560, 1600), (3840, 2160), (3840, 2400), (1366, 768), (1337, 741), (1919, 1079), (800, 600), (640, 480), (500, 900), (900, 400),
    ] {
        let scale = super::scale(width, height).unwrap();
        let picture = page().draw(&Theme::GLASS, scale, height as f32 / scale);
        let foot = (FOOT * scale) as u32;
        assert!(picture.width + 16 <= width && picture.height + foot + 7 <= height, "{width}x{height}");
        let [sheet, dock] = picture.panes[..] else { panic!("{} panes", picture.panes.len()) };
        assert!(sheet.y + sheet.height < dock.y && dock.y + dock.height == picture.height);
        assert_eq!(picture.span(sheet.y + sheet.height + 2), 0..0);
        assert!((picture.span(dock.y + 40).start + picture.span(dock.y + 40).end).abs_diff(picture.width) <= 1);
        assert_eq!(picture.alpha[0], 0);
        // The text and the help keep their room at any height, and the list has the rest.
        let height = super::layout::sheet(super::layout::height(height as f32 / scale)).height;
        let list = List::new(&page(), height);
        assert!(list.frame.bottom() + 5.0 < about_line(height, 0));
        assert!(about_line(height, 2) + 12.0 < foot_of(height) && foot_of(height) + 12.0 < height);
        assert!(list.frame.height >= 5.0 * ROW);
    }
}

fn foot_of(height: f32) -> f32 {
    super::layout::foot(height)
}

/// The sheet of a picture with room for all its rows.
fn whole() -> f32 {
    super::layout::sheet(HEIGHT).height
}

#[test]
fn the_scale_is_the_smaller_side_s() {
    assert_eq!(super::scale(1280, 720), Some(1.0));
    assert_eq!(super::scale(1920, 1080), Some(1.5));
    // 16:10 has more rows, not larger letters.
    assert_eq!(super::scale(1920, 1200), Some(1.5));
    assert_eq!(super::scale(2560, 1080), Some(1.5));
    // Letters stay legible in a small picture; in a tiny one there is no window.
    assert_eq!(super::scale(800, 600), Some(0.75));
    assert_eq!(super::scale(200, 700), None);
    assert_eq!(super::scale(1280, 150), None);
    assert_eq!(super::scale(0, 0), None);
}

#[test]
fn nothing_is_drawn_beside_the_boxes_but_the_bar() {
    let scale = 1.5;
    let mut views = Vec::new();
    for selected in 0..8 {
        for about in ["", LONG_ABOUT] {
            views.push(SettingsView { selected, about: about.into(), lead: lead("Файл не записан: диск полон.", Tone::Failure), ..page() });
        }
    }
    let mut wide = page();
    for row in &mut wide.rows {
        if let Row::Setting(s) = row {
            (s.label, s.control, s.note) = (LONGEST.repeat(2), choice(&LONGEST.repeat(2)), Some("ждёт перезапуска".into()));
        }
    }
    wide.sections = vec!["Очень длинный раздел".into(); 5];
    wide.row_keys = vec![hint(&["PgUp", "PgDn"], "на страницу дальше"); 4];
    views.push(wide);
    for view in &views {
        let picture = view.draw(&Theme::GLASS, scale, PICTURE);
        let at = |v: f32| (v * scale) as usize;
        let width = picture.width as usize;
        for (y, (row, cover)) in picture.pixels.chunks_exact(width).zip(picture.alpha.chunks_exact(width)).enumerate() {
            // (Black is the panes' own darkness, which has soft corners.)
            assert!(row[..at(EDGE) - 1].iter().all(|p| *p == [0; 3]), "selected {}", view.selected);
            assert!(row[at(BOX_RIGHT) + 2..at(WIDTH - 7.5) - 1].iter().all(|p| *p == [0; 3]));
            let glass = picture.span(y as u32);
            assert!(row.iter().enumerate().all(|(x, p)| *p == [0; 3] || glass.contains(&(x as u32))), "row {y}");
            assert!(!glass.is_empty() || cover.iter().all(|a| *a == 0), "row {y}");
        }
    }
}

#[test]
fn selecting_changes_the_two_rows_and_nothing_else() {
    let (theme, scale) = (Theme::GLASS, 1.5);
    // (A section short enough that selecting does not scroll it.)
    let mut short = page();
    short.rows.truncate(6);
    let draw = |selected| SettingsView { selected, ..short.clone() }.draw(&theme, scale, PICTURE);
    let before = draw(4);
    let list = List::new(&short, whole());
    for selected in [1, 2, 3] {
        let after = draw(selected);
        for (i, rect) in list.visible() {
            let same = between(&before, scale, rect.y, rect.bottom()) == between(&after, scale, rect.y, rect.bottom());
            assert!(same || i == 4 || i == selected, "row {i}, selected {selected}");
            assert!(!same || (i != 4 && i != selected), "row {i}, selected {selected}");
        }
        assert_eq!(between(&before, scale, 0.0, list.frame.y), between(&after, scale, 0.0, list.frame.y));
        let bottom = list.frame.bottom();
        assert_eq!(between(&before, scale, bottom, HEIGHT), between(&after, scale, bottom, HEIGHT));
    }
}

#[test]
fn the_text_moves_nothing_else() {
    let scale = 1.0;
    let above = |view: SettingsView| between(&view.draw(&Theme::GLASS, scale, PICTURE), scale, 0.0, about_line(whole(), 0) - 10.0).to_vec();
    let plain = above(page());
    for (lead, about) in [
        (None, ""), (None, LONG_ABOUT), (lead("Задано в лаунчере.", Tone::Plain), LONG_ABOUT), (lead(LONG_ABOUT, Tone::Warning), LONG_ABOUT),
    ] {
        let view = SettingsView { lead, about: about.into(), ..page() };
        let lines = super::layout::about(&view);
        assert!(lines.len() <= 3 && lines.iter().all(|line| line.rest_x(TEXT) + measure(&line.rest, LABEL) <= INNER + 1.0));
        assert!(above(view) == plain);
    }
}

#[test]
fn a_long_text_is_cut_after_a_word() {
    let cut = fit_value(LONG_ABOUT);
    assert!(cut.starts_with("Множитель") && cut.ends_with('…') && measure(&cut, NAME) <= 301.0);
    let label = fit_words("Дальность текстур, материалы высокого качества", LABEL, 200.0);
    assert_eq!(label, "Дальность текстур…");
    assert!(value_fits("Ультрапроизводительность") && !value_fits(LONG_ABOUT));
}

/// The boxes of the sections stand beside each other in their dock, with their names whole.
#[test]
fn the_sections_keep_their_places() {
    let mut view = page();
    for names in [["Главное", "Картинка", "Управление", "Клавиши", "Опыты"], ["Main", "Picture", "Controls", "Keys", "Experimental"]] {
        view.sections = names.map(String::from).into();
        let shown = sections(&view, HEIGHT);
        assert!(shown.iter().zip(names).all(|((_, shown), name)| shown == name));
        assert!(shown.windows(2).all(|w| w[0].0.right() < w[1].0.x));
        let dock = dock(&view, HEIGHT);
        assert!(shown[0].0.x > dock.x && shown[4].0.right() < dock.right() && dock.right() < WIDTH);
    }
}

/// The bar says where the list stands, and only one that does not fit needs that.
#[test]
fn a_bar_stands_beside_a_list_that_scrolls() {
    let mut view = page();
    assert!(List::new(&view, whole()).bar().is_some());
    view.rows.truncate(5);
    assert!(List::new(&view, whole()).bar().is_none());
}

#[test]
fn sentences_get_their_own_lines_and_little_words_do_not_end_one() {
    let lines = |lead: &str, about: &str| {
        let whole = |line: Line| [line.strong, line.rest].join(" ").trim().replace('\u{a0}', " ");
        paragraph(lead, about, 392.0, 3, TEXT).into_iter().map(whole).collect::<Vec<_>>()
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
    assert!(paragraph("", &"а".repeat(200), INNER, 3, TEXT)[0].rest.ends_with('…'));
}

#[test]
fn a_row_keeps_its_texts_apart_and_cuts_only_the_label() {
    let row = |label: &str, control, note| Setting { label: label.into(), control, note, quiet: false, icon: "image" };
    for label in ["HDR", "Виньетка при прицеливании", LONGEST] {
        for value in ["1", "Вкл", "Как в игре", "CapsLock, Mouse4", "Ультрапроизводительность"] {
            for note in [None, Some("ждёт перезапуска".to_owned())] {
                let row = row(label, choice(value), note);
                for (chosen, style) in [(false, LABEL), (true, NAME)] {
                    let shown = entry(&row, chosen);
                    let label_end = NAMES + measure(&shown.label, style);
                    // The text says what the selected row waits for.
                    assert_eq!(shown.note.is_some(), row.note.is_some() && !chosen);
                    let end = shown.note.as_ref().map_or(label_end, |(x, note)| {
                        assert!(*x >= label_end + 7.9 && Some(note) == row.note.as_ref());
                        x + measure(note, SMALL)
                    });
                    assert_eq!(shown.value, value);
                    assert!(end + 9.9 <= shown.less, "{label}, {value}");
                    // Every value ends on the same line, and the arrows stand beside it.
                    assert!((shown.value_x + measure(value, style) - VALUES).abs() < 0.01);
                    assert!(shown.less < shown.value_x && VALUES < shown.more && shown.more < RIGHT);
                    assert!(shown.label == label || shown.label.ends_with('…'));
                }
            }
        }
    }
    // Rows waiting beside each other stay apart by their whole names.
    for value in ["Авто", "Выкл"] {
        let waiting = entry(&row("Виньетка при прицеливании", choice(value), Some("ждёт перезапуска".into())), false);
        assert_eq!(waiting.label, "Виньетка при прицеливании");
    }
    let shown = entry(&row("Гамма", choice(&LONGEST.repeat(3)), None), true);
    assert!(shown.value.ends_with('…') && shown.label == "Гамма");
    // What an action says and a value left as it is are said only while selected.
    let action = row("Сбросить управление", Control::Action("Нажми Enter".into()), None);
    assert_eq!((entry(&action, false).value.as_str(), entry(&action, true).value.as_str()), ("", "Нажми Enter"));
    let quiet = Setting { quiet: true, ..row("Качество зеркал", choice("Как в игре"), None) };
    assert_eq!((entry(&quiet, false).value.as_str(), entry(&quiet, true).value.as_str()), ("", "Как в игре"));
}

#[test]
fn the_keys_of_the_window_stay_put_whatever_the_keys_of_the_row_are() {
    let mut view = page();
    let sheet = help(&view)[..2].to_vec();
    assert!((sheet[0].0 + measure(&sheet[0].1, SMALL) - RIGHT).abs() < 0.01);
    for keys in [vec![], vec![hint(&["↑", "↓"], "выбор"), hint(&["Enter"], "выполнить")], vec![hint(&["Backspace"], "выполнить"); 5]] {
        view.row_keys = keys;
        let help = help(&view);
        assert_eq!(help[..2], sheet[..]);
        let mut x = LEFT;
        for (at, text) in &help[2..] {
            assert!(*at >= x && (text.is_empty() || at + measure(text, SMALL) <= sheet[1].0));
            x = at + measure(text, SMALL);
        }
    }
}

#[test]
fn the_selected_row_is_in_the_middle_but_at_the_ends_of_the_list() {
    let mut view = page();
    let last = view.rows.len() - 1;
    let middle = List::new(&view, whole()).frame.y + 3.0 * ROW;
    let mut before = 0.0;
    for selected in 1..=last {
        view.selected = selected;
        let list = List::new(&view, whole());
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
    assert_eq!(before, List::new(&view, whole()).most);
    // A section that fits does not scroll.
    view.rows.truncate(5);
    view.selected = 4;
    let list = List::new(&view, whole());
    assert_eq!((list.most, list.scroll), (0.0, 0.0));
}

#[test]
fn a_low_picture_has_fewer_rows() {
    let rows = |picture: f32| List::new(&page(), sheet(super::layout::height(picture)).height).frame.height / ROW;
    assert_eq!((rows(PICTURE), rows(1000.0), rows(500.0)), (8.0, 8.0, 6.0));
    assert_eq!(JUMP, 7);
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
fn while_a_key_is_awaited_only_its_row_is_lit() {
    let (theme, scale) = (Theme::parse("accent=#00ff00"), 1.5);
    let mut view = SettingsView { selected: 4, ..page() };
    let list = List::new(&view, whole());
    let of = |n: usize| list.visible().find(|(i, _)| *i == n).unwrap().1;
    let lit = |view: &SettingsView| {
        let picture = view.draw(&theme, scale, PICTURE);
        let has = |r: Rect, colour: Rgb| {
            let at = |v: f32| (v * scale) as usize;
            let rows = picture.pixels.chunks_exact(picture.width as usize);
            rows.skip(at(r.y)).take(at(r.height)).any(|row| row[at(r.x)..at(r.right())].contains(&colour.0))
        };
        (has(sections(view, HEIGHT)[4].0, theme.accent), has(of(2), theme.fg), has(of(4), super::draw::CHOSEN))
    };
    assert_eq!(lit(&view), (true, true, true));
    if let Row::Setting(s) = &mut view.rows[4] {
        s.control = Control::Key { text: "Нажми клавишу".into(), listening: true };
    }
    assert_eq!(lit(&view), (false, false, true));
}

#[test]
fn the_section_is_a_white_button_and_no_row_has_a_band() {
    let theme = Theme::GLASS;
    let picture = page().draw(&theme, 1.0, PICTURE);
    let at = |x: f32, y: f32| {
        let i = y as usize * picture.width as usize + x as usize;
        (picture.pixels[i], picture.alpha[i])
    };
    let row = |n| List::new(&page(), whole()).visible().find(|(i, _)| *i == n).unwrap().1;
    // The panes' own darkness, over which the letters are legible also before a bright sky.
    let bare = ([0; 3], 107);
    assert_eq!(page().selected, 1);
    assert_eq!([1, 2].map(|n| at(EDGE + 5.0, row(n).center().y)), [bare; 2]);
    let frames = sections(&page(), HEIGHT);
    assert_eq!(at(frames[4].0.x + 5.0, frames[4].0.center().y), (theme.accent.0, 255));
    assert_eq!(at(frames[0].0.x + 5.0, frames[0].0.center().y), bare);
}

/// The selected row alone has another colour and the arrows.
#[test]
fn only_the_selected_row_is_pink_and_has_arrows() {
    let (view, scale) = (SettingsView { selected: 2, ..page() }, 1.5);
    let picture = view.draw(&Theme::GLASS, scale, PICTURE);
    let lit = |rect: Rect, left: f32, right: f32| {
        let at = |v: f32| (v * scale) as usize;
        let rows = picture.pixels.chunks_exact(picture.width as usize).skip(at(rect.y)).take(at(rect.height));
        let (mut pink, mut any) = (false, false);
        for p in rows.flat_map(|row| &row[at(left)..at(right)]) {
            pink |= *p == super::draw::CHOSEN.0;
            any |= *p != [0; 3];
        }
        (pink, any)
    };
    for (i, rect) in List::new(&view, whole()).visible() {
        let selected = i == view.selected;
        assert_eq!(lit(rect, EDGE, BOX_RIGHT).0, selected, "row {i}");
        // Beside the values, where the second arrow stands.
        if i > 0 {
            assert_eq!(lit(rect, VALUES + 5.0, RIGHT + 5.0), (selected, selected), "row {i}");
        }
    }
}

/// For the eye: `LARP_TEST_OUT`, a folder.
#[test]
#[ignore = "writes pictures"]
fn picture() {
    let to = std::env::var("LARP_TEST_OUT").unwrap();
    let rows = [
        ("Апскейлер", "TENSOR", "maximize-2"), ("Режим апскейлера", "Баланс", "gauge"), ("Резкость", "0,3", "sparkles"),
        ("Предел кадров", "120", "timer"), ("Генерация кадров", "6×", "layers"), ("Чем дорисовывать", "TENSOR", "cpu"),
        ("NVIDIA Reflex", "С разгоном", "zap"), ("Текстуры", "На уровень ниже", "image"),
        ("Дальность прорисовки", "70\u{a0}%", "mountain"), ("Пешеходы", "85\u{a0}%", "users"), ("Машины", "85\u{a0}%", "car"),
    ];
    let row = |(label, value, icon): (&str, &str, &'static str)| {
        Row::Setting(Setting { label: label.into(), control: choice(value), note: None, quiet: false, icon })
    };
    let view = SettingsView {
        section: 0,
        rows: rows.map(row).into(),
        selected: 4,
        about: "Дорисовывает кадры между настоящими. Нужен апскейлер.".into(),
        ..page()
    };
    for (width, height) in [(1920, 1080), (1366, 768), (1280, 720), (2560, 1440), (3840, 2160)] {
        let scale = super::scale(width, height).unwrap();
        let began = std::time::Instant::now();
        let picture = view.draw(&Theme::GLASS, scale, height as f32 / scale);
        eprintln!("the menu in {width}x{height}: {:?}, {}x{}, {:?}", began.elapsed(), picture.width, picture.height, picture.panes);
        crate::canvas::write(&picture, &format!("{to}/f10-in-{width}.rgba"));
    }
}

#[test]
fn an_empty_page_is_drawn() {
    let mut view = page();
    view.rows.clear();
    view.sections.clear();
    view.row_keys.clear();
    view.sheet_keys.clear();
    view.selected = 7;
    assert_eq!(view.draw(&Theme::GLASS, 1.0, PICTURE).height, HEIGHT as u32);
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
