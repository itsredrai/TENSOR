//! What the menu offers: vehicles, places, hours, weathers, speeds.

use super::title::Point;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind {
    Land,
    Boat,
    Air,
}

/// A vehicle by its model's name.
pub struct Car {
    pub model: &'static str,
    pub what: &'static str,
    pub kind: Kind,
}

const fn car(model: &'static str, what: &'static str) -> Car {
    Car { model, what, kind: Kind::Land }
}

/// Sports cars, muscle cars, saloons, SUVs, pickups, big ones, bikes, boats, helicopters, planes.
pub const CARS: [Car; 29] = [
    car("banshee", "спорткар"),
    car("cypher", "спорткар"),
    car("coquette", "спорткар"),
    car("cheetah2", "спорткар"),
    car("infernus2", "спорткар"),
    car("tempesta", "суперкар"),
    car("dominator", "маслкар"),
    car("gauntlet4", "маслкар"),
    car("stallion", "маслкар"),
    car("stanier", "седан"),
    car("schafter3", "седан"),
    car("buffalo", "седан"),
    car("granger", "внедорожник"),
    car("baller2", "внедорожник"),
    car("landstalker2", "внедорожник"),
    car("bison", "пикап"),
    car("sandkingxt", "пикап"),
    car("rebel", "пикап"),
    car("bus2", "автобус"),
    car("sanchez", "мотоцикл"),
    car("double", "мотоцикл"),
    car("nightblade2", "мотоцикл"),
    Car { model: "speeder700gt", what: "катер", kind: Kind::Boat },
    Car { model: "dinghy", what: "лодка", kind: Kind::Boat },
    Car { model: "seashark", what: "гидроцикл", kind: Kind::Boat },
    Car { model: "maverick", what: "вертолёт", kind: Kind::Air },
    Car { model: "buzzard", what: "вертолёт", kind: Kind::Air },
    Car { model: "duster", what: "самолёт", kind: Kind::Air },
    Car { model: "shamal", what: "самолёт", kind: Kind::Air },
];

pub fn kind_of(model: &str) -> Kind {
    CARS.iter().find(|c| c.model == model).map_or(Kind::Land, |c| c.kind)
}

/// A place on the map. A trip ends on the road nearest to it, at the road's own height.
pub struct Place {
    pub name: &'static str,
    pub x: f32,
    pub y: f32,
}

const fn place(name: &'static str, x: f32, y: f32) -> Place {
    Place { name, x, y }
}

/// The tall buildings first, then the rest of the city, the beach, the port, the airport, the
/// islands, the swamp and the other towns.
pub const PLACES: [Place; 30] = [
    place("Downtown, небоскрёбы", -562.7, 34.1),
    place("Downtown, север", -549.4, 189.0),
    place("Downtown, юг", -510.0, -458.5),
    place("Tequesta, высотки", -830.0, -1094.1),
    place("Tequesta Retreat", -116.4, -1073.7),
    place("Little Cuba", -1146.3, 77.1),
    place("Bayside", -432.0, 1369.9),
    place("Crosstown", -711.8, 1161.3),
    place("La Perle", -788.6, 1673.1),
    place("Decor District", -208.6, 2182.9),
    place("Stockyard", -317.9, 1903.0),
    place("Ocean Beach, пляж", 1706.0, 483.1),
    place("Washington Beach, пляж", 1583.8, 2288.0),
    place("Порт Vice City", 715.3, -516.2),
    place("Аэропорт VCIA", -2453.1, -738.3),
    place("Starfish Island", 784.4, 488.0),
    place("Gloriana Key", 819.2, -1597.8),
    place("Key Lento, острова", -2371.8, -6129.9),
    place("Southwind, острова", -6340.3, -6470.6),
    place("Grassrivers, болота", -4733.0, -2423.6),
    place("Buckskin Swamp, болота", -4093.0, 1121.5),
    place("Hamlet", -2762.5, -3391.8),
    place("Port Gellhorn", -6329.9, 4107.5),
    place("Ambrosia", -3051.7, 4044.3),
    place("Belville", -971.3, 3301.2),
    place("Waning Sands", -588.7, 4866.0),
    place("Emerald Springs", -3778.8, 2586.5),
    place("Kalaga", -3157.8, 6921.3),
    place("Millport", -1289.7, 6683.5),
    place("Wild Hog, аэродром", -7433.6, 3255.6),
];

/// The first place whose name has `part` in it, whatever the letters' size.
pub fn place_named(part: &str) -> Option<usize> {
    let part = part.to_lowercase();
    PLACES.iter().position(|p| p.name.to_lowercase().contains(&part))
}

pub const TIMES: [(&str, u32); 4] = [("Утро", 8), ("Полдень", 12), ("Закат", 19), ("Ночь", 0)];

/// The word shown, the words a command may use, and the title's name (none: as the story has it).
pub const WEATHERS: [(&str, &[&str], Option<&str>); 6] = [
    ("Ясно", &["clear", "sunny"], Some("sunny")),
    ("Облака", &["cloudy", "clouds"], Some("clouds")),
    ("Дождь", &["rain"], Some("rain")),
    ("Гроза", &["storm", "thunder"], Some("thunderstorm")),
    ("Туман", &["fog"], Some("fog")),
    ("Как в игре", &["normal", "off"], None),
];

pub fn weather_named(word: &str) -> Option<usize> {
    let word = word.to_lowercase();
    WEATHERS.iter().position(|(shown, words, _)| shown.to_lowercase() == word || words.contains(&word.as_str()))
}

pub const SPEEDS: [f32; 4] = [10.0, 15.0, 25.0, 35.0];

/// The horizontal distance.
pub fn apart(a: Point, b: Point) -> f32 {
    (a[0] - b[0]).hypot(a[1] - b[1])
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_tall_buildings_come_first() {
        assert!(PLACES[..3].iter().all(|p| p.name.starts_with("Downtown")));
        assert_eq!(place_named("downtown"), Some(0));
        assert_eq!(place_named("ПОРТ"), Some(13));
        assert_eq!(place_named("vcia"), Some(14));
        assert_eq!(place_named("atlantis"), None);
    }

    #[test]
    fn the_vehicles_go_from_fast_cars_to_planes() {
        let kinds: Vec<_> = CARS.iter().map(|c| c.kind).collect();
        let first = |k: Kind| kinds.iter().position(|&x| x == k).unwrap();
        assert!(first(Kind::Land) == 0 && first(Kind::Boat) < first(Kind::Air));
        assert_eq!(kind_of("dinghy"), Kind::Boat);
        assert_eq!(kind_of("mesa"), Kind::Land);
        for (n, c) in CARS.iter().enumerate() {
            assert!(CARS[n + 1..].iter().all(|o| o.model != c.model), "{} twice", c.model);
        }
    }

    #[test]
    fn a_weather_goes_by_any_of_its_words() {
        assert_eq!(weather_named("Дождь"), Some(2));
        assert_eq!(weather_named("clouds"), Some(1));
        assert_eq!(weather_named("normal"), Some(5));
        assert_eq!(weather_named("snow"), None);
    }
}
