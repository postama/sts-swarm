//! Immutable room topology and public projection for a single Act
//! (`Spire.RunMap` + `Spire.Content.BoardGame.Maps`).

use std::collections::{BTreeMap, BTreeSet};

use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

use crate::catalog::{
    BoardGameCatalog, MapLayout, MapTokenPools, RunMap as CatalogRunMap,
    RunMapRoom as CatalogRunMapRoom,
};
use crate::rng::Rng;

/// Back color of a hidden map token (`:dark` | `:light`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum TokenColor {
    Dark,
    Light,
}

impl TokenColor {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Dark => "dark",
            Self::Light => "light",
        }
    }

    pub fn from_str(s: &str) -> Result<Self, String> {
        match s {
            "dark" => Ok(Self::Dark),
            "light" => Ok(Self::Light),
            other => Err(format!("unknown token color: {other}")),
        }
    }
}

/// Room category on the Act map (`Spire.RunMap`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RoomKind {
    Combat,
    Elite,
    Event,
    Campfire,
    Treasure,
    Shop,
    Boss,
}

impl RoomKind {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Combat => "combat",
            Self::Elite => "elite",
            Self::Event => "event",
            Self::Campfire => "campfire",
            Self::Treasure => "treasure",
            Self::Shop => "shop",
            Self::Boss => "boss",
        }
    }

    pub fn from_str(s: &str) -> Result<Self, String> {
        match s {
            "combat" => Ok(Self::Combat),
            "elite" => Ok(Self::Elite),
            "event" => Ok(Self::Event),
            "campfire" => Ok(Self::Campfire),
            "treasure" => Ok(Self::Treasure),
            "shop" => Ok(Self::Shop),
            "boss" => Ok(Self::Boss),
            other => Err(format!("unknown room kind: {other}")),
        }
    }
}

/// Act region identifier (`:exordium` | `:city` | `:beyond` | `:ending`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ActRegion {
    Exordium,
    City,
    Beyond,
    Ending,
}

impl ActRegion {
    pub const fn acts() -> [ActRegion; 3] {
        [Self::Exordium, Self::City, Self::Beyond]
    }

    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Exordium => "exordium",
            Self::City => "city",
            Self::Beyond => "beyond",
            Self::Ending => "ending",
        }
    }

    pub fn from_str(s: &str) -> Result<Self, String> {
        match s {
            "exordium" => Ok(Self::Exordium),
            "city" => Ok(Self::City),
            "beyond" => Ok(Self::Beyond),
            "ending" => Ok(Self::Ending),
            other => Err(format!("unknown act region: {other}")),
        }
    }

    pub const fn next(self) -> Option<Self> {
        match self {
            Self::Exordium => Some(Self::City),
            Self::City => Some(Self::Beyond),
            Self::Beyond => Some(Self::Ending),
            Self::Ending => None,
        }
    }
}

/// A room and the token placed on its printed space (`Spire.RunMap.Room`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RunMapRoom {
    pub key: String,
    pub kind: RoomKind,
    pub row: i64,
    pub token: bool,
    pub token_back: Option<TokenColor>,
    pub burning: bool,
}

impl RunMapRoom {
    pub fn from_catalog_room(room: &CatalogRunMapRoom) -> Result<Self, String> {
        let token_back = match &room.token_back {
            Some(s) => Some(TokenColor::from_str(s)?),
            None => None,
        };
        Ok(Self {
            key: room.key.clone(),
            kind: RoomKind::from_str(&room.kind)?,
            row: room.row,
            token: room.token,
            token_back,
            burning: room.burning,
        })
    }

    fn is_valid(&self) -> bool {
        !self.key.is_empty()
            && self.row >= 0
            && (self.token || self.token_back.is_none())
            && (!self.burning || self.kind == RoomKind::Elite)
    }
}

/// Generated Acts I–III maps plus advanced RNG state.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MapsGenResult {
    pub maps: BTreeMap<ActRegion, RunMap>,
    pub rng: Rng,
}

/// Immutable room topology for a single Act (`Spire.RunMap`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RunMap {
    pub rooms: BTreeMap<String, RunMapRoom>,
    pub paths: Vec<(String, String)>,
    pub start: String,
}

impl RunMap {
    pub fn new(
        rooms: Vec<RunMapRoom>,
        paths: Vec<(String, String)>,
        start: String,
    ) -> Result<Self, String> {
        let mut index = BTreeMap::new();
        for room in rooms {
            if !room.is_valid() {
                return Err("invalid run map".to_owned());
            }
            if index.insert(room.key.clone(), room).is_some() {
                return Err("invalid run map".to_owned());
            }
        }
        let map = Self {
            rooms: index,
            paths,
            start,
        };
        map.validate()?;
        Ok(map)
    }

    pub fn validate(&self) -> Result<(), String> {
        if !self.rooms.contains_key(&self.start) {
            return Err("invalid run map".to_owned());
        }
        for (key, room) in &self.rooms {
            if &room.key != key || !room.is_valid() {
                return Err("invalid run map".to_owned());
            }
        }
        let mut seen_paths = BTreeSet::new();
        for (from, to) in &self.paths {
            if !seen_paths.insert((from.as_str(), to.as_str())) {
                return Err("invalid run map".to_owned());
            }
            let (Some(lower), Some(upper)) = (self.rooms.get(from), self.rooms.get(to)) else {
                return Err("invalid run map".to_owned());
            };
            if upper.row != lower.row + 1 {
                return Err("invalid run map".to_owned());
            }
        }
        Ok(())
    }

    /// Converts a printed `MapLayout` (no unresolved `"dark"` / `"light"` token slots) into a `RunMap`.
    pub fn from_layout(layout: &MapLayout) -> Result<Self, String> {
        let mut rooms = Vec::with_capacity(layout.rooms.len());
        for entry in &layout.rooms {
            let (key, row, kind_str) = &entry.items;
            if kind_str == "dark" || kind_str == "light" {
                return Err(format!(
                    "map layout room {key} has unresolved token slot {kind_str}"
                ));
            }
            rooms.push(RunMapRoom {
                key: key.clone(),
                kind: RoomKind::from_str(kind_str)?,
                row: *row,
                token: false,
                token_back: None,
                burning: false,
            });
        }
        let paths = layout
            .paths
            .iter()
            .map(|p| (p.items.0.clone(), p.items.1.clone()))
            .collect();
        Self::new(rooms, paths, layout.start.clone())
    }

    /// Converts an exported catalog `RunMap` (such as an ending layout) into `RunMap`.
    pub fn from_catalog_map(map: &CatalogRunMap) -> Result<Self, String> {
        let mut rooms = Vec::with_capacity(map.rooms.len());
        for room in map.rooms.values() {
            rooms.push(RunMapRoom::from_catalog_room(room)?);
        }
        let paths = map
            .paths
            .iter()
            .map(|p| (p.items.0.clone(), p.items.1.clone()))
            .collect();
        Self::new(rooms, paths, map.start.clone())
    }

    /// Deals a `MapLayout` with token pools (`Spire.Content.BoardGame.Maps.deal/2`).
    pub fn deal_layout(
        layout: &MapLayout,
        token_pools: &MapTokenPools,
        mut rng: Rng,
    ) -> Result<(Self, Rng), String> {
        let dark_slots = layout.rooms.iter().filter(|r| r.items.2 == "dark").count();
        let light_slots = layout.rooms.iter().filter(|r| r.items.2 == "light").count();
        if dark_slots != token_pools.dark.len() || light_slots != token_pools.light.len() {
            return Err("expected eight dark slots and seven light slots in map layout".to_owned());
        }

        let mut dark = token_pools.dark.clone();
        rng.shuffle(&mut dark);
        let mut light = token_pools.light.clone();
        rng.shuffle(&mut light);

        let mut dark_iter = dark.into_iter();
        let mut light_iter = light.into_iter();
        let mut rooms = Vec::with_capacity(layout.rooms.len());

        for entry in &layout.rooms {
            let (key, row, slot) = &entry.items;
            let room = match slot.as_str() {
                "dark" => {
                    let kind_str = dark_iter
                        .next()
                        .ok_or_else(|| "exhausted dark token pool".to_owned())?;
                    RunMapRoom {
                        key: key.clone(),
                        kind: RoomKind::from_str(&kind_str)?,
                        row: *row,
                        token: true,
                        token_back: Some(TokenColor::Dark),
                        burning: false,
                    }
                }
                "light" => {
                    let kind_str = light_iter
                        .next()
                        .ok_or_else(|| "exhausted light token pool".to_owned())?;
                    RunMapRoom {
                        key: key.clone(),
                        kind: RoomKind::from_str(&kind_str)?,
                        row: *row,
                        token: true,
                        token_back: Some(TokenColor::Light),
                        burning: false,
                    }
                }
                kind_str => RunMapRoom {
                    key: key.clone(),
                    kind: RoomKind::from_str(kind_str)?,
                    row: *row,
                    token: false,
                    token_back: None,
                    burning: false,
                },
            };
            rooms.push(room);
        }

        let paths = layout
            .paths
            .iter()
            .map(|p| (p.items.0.clone(), p.items.1.clone()))
            .collect();
        let map = Self::new(rooms, paths, layout.start.clone())?;
        validate_route(&map)?;
        Ok((map, rng))
    }

    /// Selects a layout per Act and deals fresh pools of map tokens (`Maps.generate/1`).
    pub fn generate(catalog: &BoardGameCatalog, mut rng: Rng) -> Result<MapsGenResult, String> {
        let mut maps = BTreeMap::new();
        for act in ActRegion::acts() {
            let variants = catalog
                .maps
                .standard_layouts
                .get(act.as_str())
                .ok_or_else(|| format!("missing map layouts for {}", act.as_str()))?;
            if variants.is_empty() {
                return Err(format!(
                    "expected at least one map layout for {}",
                    act.as_str()
                ));
            }
            let layout = if variants.len() == 1 {
                &variants[0]
            } else {
                let choice = rng.random();
                let idx = (choice * (variants.len() as f64)) as usize;
                &variants[idx.min(variants.len() - 1)]
            };
            let (map, next_rng) = Self::deal_layout(layout, &catalog.maps.token_pools, rng)?;
            rng = next_rng;
            maps.insert(act, map);
        }
        Ok(MapsGenResult { maps, rng })
    }

    /// Builds the Act IV ending map (`Spire.RunMap.ending/1`).
    pub fn ending(ascension: i64) -> Result<Self, String> {
        if !(0..=13).contains(&ascension) {
            return Err(format!("invalid ascension level: {ascension}"));
        }
        let mut route: Vec<(&str, RoomKind)> = vec![
            ("act4_rest", RoomKind::Campfire),
            ("act4_shop", RoomKind::Shop),
        ];
        if ascension >= 11 {
            route.push(("act4_guardians", RoomKind::Elite));
        }
        route.push(("act4_heart", RoomKind::Boss));

        let rooms: Vec<RunMapRoom> = route
            .iter()
            .enumerate()
            .map(|(row, &(key, kind))| RunMapRoom {
                key: key.to_owned(),
                kind,
                row: row as i64,
                token: false,
                token_back: None,
                burning: false,
            })
            .collect();

        let paths: Vec<(String, String)> = route
            .windows(2)
            .map(|w| (w[0].0.to_owned(), w[1].0.to_owned()))
            .collect();

        Self::new(rooms, paths, "act4_rest".to_owned())
    }

    pub fn room(&self, key: &str) -> Result<&RunMapRoom, String> {
        self.rooms
            .get(key)
            .ok_or_else(|| format!("unknown map room: {key}"))
    }

    pub fn exits(&self, origin: &str) -> Vec<String> {
        self.paths
            .iter()
            .filter(|(from, _)| from == origin)
            .map(|(_, to)| to.clone())
            .collect()
    }

    pub fn above(&self, origin: &str) -> Vec<String> {
        let Some(origin_room) = self.rooms.get(origin) else {
            return Vec::new();
        };
        let row = origin_room.row;
        let mut higher: Vec<&RunMapRoom> = self.rooms.values().filter(|r| r.row > row).collect();
        higher.sort_by(|a, b| (a.row, &a.key).cmp(&(b.row, &b.key)));
        higher.into_iter().map(|r| r.key.clone()).collect()
    }

    pub fn mark_burning_elite(mut self, mut rng: Rng) -> Result<(Self, Rng), String> {
        if self.rooms.values().any(|r| r.burning) {
            return Ok((self, rng));
        }
        let candidates: Vec<String> = self
            .rooms
            .values()
            .filter(|r| {
                r.kind == RoomKind::Combat && r.token && r.token_back != Some(TokenColor::Light)
            })
            .map(|r| r.key.clone())
            .collect();
        // `self.rooms` is a BTreeMap keyed by `room.key`, so `candidates` is already sorted by `key`.
        if candidates.is_empty() {
            return Ok((self, rng));
        }
        let value = rng.random();
        let idx = ((value * (candidates.len() as f64)) as usize).min(candidates.len() - 1);
        let key = &candidates[idx];
        let room = self
            .rooms
            .get_mut(key)
            .ok_or_else(|| format!("missing candidate room {key}"))?;
        room.kind = RoomKind::Elite;
        room.burning = true;
        Ok((self, rng))
    }

    pub fn clear_burning_elites(mut self) -> Self {
        for room in self.rooms.values_mut() {
            if room.burning && room.token {
                room.kind = RoomKind::Combat;
                room.burning = false;
            } else {
                room.burning = false;
            }
        }
        self
    }

    /// Public map projection matching `Spire.RunMap.observe/1` (omits `token`, sorts rooms by `(row, key)`).
    pub fn observe(&self) -> Value {
        let mut ordered: Vec<&RunMapRoom> = self.rooms.values().collect();
        ordered.sort_by(|a, b| (a.row, &a.key).cmp(&(b.row, &b.key)));

        let rooms: Vec<Value> = ordered
            .into_iter()
            .map(|room| {
                json!({
                    "key": room.key,
                    "row": room.row,
                    "kind": room.kind,
                    "burning": room.burning,
                    "token_back": room.token_back,
                })
            })
            .collect();

        let paths: Vec<Value> = self
            .paths
            .iter()
            .map(|(from, to)| json!([from, to]))
            .collect();

        json!({
            "start": self.start,
            "rooms": rooms,
            "paths": paths,
        })
    }
}

fn validate_route(map: &RunMap) -> Result<(), String> {
    let start_room = map.room(&map.start)?;
    if start_room.row != 0 || start_room.kind != RoomKind::Combat || start_room.token {
        return Err("map layout must connect a printed starting encounter to one boss".to_owned());
    }
    let boss_count = map
        .rooms
        .values()
        .filter(|r| r.kind == RoomKind::Boss)
        .count();
    if boss_count != 1 {
        return Err("map layout must connect a printed starting encounter to one boss".to_owned());
    }
    let mut reachable: BTreeSet<&str> = BTreeSet::new();
    reachable.insert(map.start.as_str());
    let mut origins: BTreeSet<&str> = BTreeSet::new();
    for (from, to) in &map.paths {
        origins.insert(from.as_str());
        reachable.insert(to.as_str());
    }
    for room in map.rooms.values() {
        let is_boss = room.kind == RoomKind::Boss;
        let is_origin = origins.contains(room.key.as_str());
        if !reachable.contains(room.key.as_str()) || is_boss != !is_origin {
            return Err(
                "map layout must connect a printed starting encounter to one boss".to_owned(),
            );
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ast::Tuple;

    fn load_catalog() -> BoardGameCatalog {
        BoardGameCatalog::from_json(include_str!("../../../data/board_game_catalog.json")).unwrap()
    }

    #[test]
    fn generates_valid_acts_one_to_three_maps_deterministically() {
        let catalog = load_catalog();
        let res1 = RunMap::generate(&catalog, Rng::new(42)).unwrap();
        let res2 = RunMap::generate(&catalog, Rng::new(42)).unwrap();
        assert_eq!(res1, res2);
        assert_eq!(res1.maps.len(), 3);

        for region in ActRegion::acts() {
            let map = &res1.maps[&region];
            map.validate().unwrap();
            assert_eq!(map.start, "r0_1");
            assert_eq!(map.room("r0_1").unwrap().kind, RoomKind::Combat);
            assert!(!map.room("r0_1").unwrap().token);
            assert_eq!(map.room("boss").unwrap().kind, RoomKind::Boss);

            let dark_count = map
                .rooms
                .values()
                .filter(|r| r.token_back == Some(TokenColor::Dark))
                .count();
            let light_count = map
                .rooms
                .values()
                .filter(|r| r.token_back == Some(TokenColor::Light))
                .count();
            assert_eq!(dark_count, 8);
            assert_eq!(light_count, 7);
            assert!(map.rooms.values().all(|r| !r.burning));
        }

        // Verify exits and above preserve expected order.
        let ex = &res1.maps[&ActRegion::Exordium];
        assert_eq!(ex.exits("r0_1"), vec!["r1_1", "r1_2", "r1_3"]);
        let above_r10 = ex.above("r10_1");
        assert_eq!(above_r10, vec!["r11_1", "r11_2", "r11_3", "r11_4", "boss"]);
    }

    #[test]
    fn ending_maps_match_catalog_across_ascensions() {
        let catalog = load_catalog();
        for asc in 0..=13 {
            let map = RunMap::ending(asc).unwrap();
            let cat_map = RunMap::from_catalog_map(&catalog.maps.ending[&asc.to_string()]).unwrap();
            assert_eq!(map, cat_map);
            if asc < 11 {
                assert_eq!(map.rooms.len(), 3);
                assert!(!map.rooms.contains_key("act4_guardians"));
            } else {
                assert_eq!(map.rooms.len(), 4);
                assert_eq!(map.room("act4_guardians").unwrap().kind, RoomKind::Elite);
            }
        }
        assert!(RunMap::ending(-1).is_err());
        assert!(RunMap::ending(14).is_err());
    }

    #[test]
    fn mark_and_clear_burning_elite_obeys_dark_combat_token_rules() {
        let catalog = load_catalog();
        let gen = RunMap::generate(&catalog, Rng::new(7)).unwrap();
        let ex = gen.maps[&ActRegion::Exordium].clone();

        let candidates: Vec<String> = ex
            .rooms
            .values()
            .filter(|r| {
                r.kind == RoomKind::Combat && r.token && r.token_back != Some(TokenColor::Light)
            })
            .map(|r| r.key.clone())
            .collect();
        assert!(!candidates.is_empty());

        let (marked, rng_after) = ex.clone().mark_burning_elite(Rng::new(99)).unwrap();
        assert_ne!(rng_after.state(), 99);
        let burning_rooms: Vec<&RunMapRoom> = marked.rooms.values().filter(|r| r.burning).collect();
        assert_eq!(burning_rooms.len(), 1);
        let b = burning_rooms[0];
        assert!(candidates.contains(&b.key));
        assert_eq!(b.kind, RoomKind::Elite);
        assert_eq!(b.token_back, Some(TokenColor::Dark));

        // Marking an already-burning map does not consume RNG or mark another room.
        let (re_marked, rng_unchanged) = marked.clone().mark_burning_elite(rng_after).unwrap();
        assert_eq!(re_marked, marked);
        assert_eq!(rng_unchanged.state(), rng_after.state());

        let cleared = marked.clear_burning_elites();
        assert_eq!(cleared, ex);
        assert!(cleared.rooms.values().all(|r| !r.burning));
    }

    #[test]
    fn observe_omits_token_and_sorts_by_row_then_key() {
        let rooms = vec![
            RunMapRoom {
                key: "b".to_owned(),
                kind: RoomKind::Event,
                row: 1,
                token: true,
                token_back: Some(TokenColor::Light),
                burning: false,
            },
            RunMapRoom {
                key: "a".to_owned(),
                kind: RoomKind::Combat,
                row: 0,
                token: false,
                token_back: None,
                burning: false,
            },
            RunMapRoom {
                key: "c".to_owned(),
                kind: RoomKind::Boss,
                row: 2,
                token: false,
                token_back: None,
                burning: false,
            },
            RunMapRoom {
                key: "a2".to_owned(),
                kind: RoomKind::Shop,
                row: 1,
                token: false,
                token_back: None,
                burning: false,
            },
        ];
        let map = RunMap::new(
            rooms,
            vec![
                ("a".to_owned(), "b".to_owned()),
                ("a".to_owned(), "a2".to_owned()),
                ("b".to_owned(), "c".to_owned()),
                ("a2".to_owned(), "c".to_owned()),
            ],
            "a".to_owned(),
        )
        .unwrap();

        let obs = map.observe();
        assert_eq!(obs["start"], "a");
        assert_eq!(
            obs["paths"],
            json!([["a", "b"], ["a", "a2"], ["b", "c"], ["a2", "c"]])
        );
        let obs_rooms = obs["rooms"].as_array().unwrap();
        let keys: Vec<&str> = obs_rooms
            .iter()
            .map(|r| r["key"].as_str().unwrap())
            .collect();
        assert_eq!(keys, vec!["a", "a2", "b", "c"]);
        for r in obs_rooms {
            assert!(r.get("token").is_none());
            assert!(r.get("token_back").is_some());
        }
    }

    #[test]
    fn validates_room_and_path_invariants_and_from_layout() {
        // Invalid token_back when token == false
        assert!(RunMap::new(
            vec![RunMapRoom {
                key: "start".to_owned(),
                kind: RoomKind::Combat,
                row: 0,
                token: false,
                token_back: Some(TokenColor::Dark),
                burning: false,
            }],
            vec![],
            "start".to_owned(),
        )
        .is_err());

        // Invalid burning on non-elite
        assert!(RunMap::new(
            vec![RunMapRoom {
                key: "start".to_owned(),
                kind: RoomKind::Combat,
                row: 0,
                token: true,
                token_back: Some(TokenColor::Dark),
                burning: true,
            }],
            vec![],
            "start".to_owned(),
        )
        .is_err());

        // Valid printed layout via from_layout
        let printed = MapLayout {
            start: "s".to_owned(),
            rooms: vec![
                Tuple {
                    items: ("s".to_owned(), 0, "combat".to_owned()),
                },
                Tuple {
                    items: ("b".to_owned(), 1, "boss".to_owned()),
                },
            ],
            paths: vec![Tuple {
                items: ("s".to_owned(), "b".to_owned()),
            }],
        };
        let map = RunMap::from_layout(&printed).unwrap();
        assert_eq!(map.rooms.len(), 2);

        // Layout with unresolved token slot fails from_layout
        let undealt = MapLayout {
            start: "s".to_owned(),
            rooms: vec![
                Tuple {
                    items: ("s".to_owned(), 0, "combat".to_owned()),
                },
                Tuple {
                    items: ("t".to_owned(), 1, "dark".to_owned()),
                },
            ],
            paths: vec![Tuple {
                items: ("s".to_owned(), "t".to_owned()),
            }],
        };
        assert!(RunMap::from_layout(&undealt).is_err());
    }
}
