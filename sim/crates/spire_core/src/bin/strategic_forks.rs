use spire_core::{
    evaluate_campaigns_forks, BoardGameCatalog, CampaignForkCase, CampaignModel,
    CharacterSelection, ContinuationTacticalMode, DecisionForkCategory, ForkEvalConfig,
    ForkEvalReport, ForkPairingStrategy,
};
use std::{env, fs, path::PathBuf, process::ExitCode};

const USAGE: &str = "Usage: strategic_forks [OPTIONS]\n\
  --catalog <path> --model <swc2_path> | --zero-model\n\
  --width <usize> --heads <usize> --layers <usize>\n\
  --seeds <start..end|start..=end|csv> --character <all|ironclad|silent|defect|watcher>\n\
  --ascension <0..=13> --categories <reward,upgrade,route,shop>\n\
  --pairing <chosen_vs_alternatives|take_vs_skip|all_pairs> --replicates <usize>\n\
  --tactical-mode <search|greedy_preview> --simulations <usize> --depth <usize>\n\
  --max-forks-per-run <usize> --max-forks-per-category <usize> --max-decisions <usize>\n\
  --horizon-floors <usize> --json --help";

#[derive(Debug)]
struct Options {
    catalog: PathBuf,
    model: Option<PathBuf>,
    zero_model: bool,
    width: usize,
    heads: usize,
    layers: usize,
    seeds: Vec<i64>,
    character: CharacterSelection,
    ascension: u8,
    config: ForkEvalConfig,
    json: bool,
}
impl Default for Options {
    fn default() -> Self {
        Self {
            catalog: PathBuf::from(concat!(
                env!("CARGO_MANIFEST_DIR"),
                "/../../data/board_game_catalog.json"
            )),
            model: None,
            zero_model: false,
            width: 16,
            heads: 2,
            layers: 1,
            seeds: vec![0, 1, 2, 3],
            character: CharacterSelection::All,
            ascension: 0,
            config: ForkEvalConfig::default(),
            json: false,
        }
    }
}
fn number<T: std::str::FromStr>(flag: &str, value: &str) -> Result<T, String> {
    value
        .parse()
        .map_err(|_| format!("invalid value for {flag}: {value}"))
}
fn parse_seeds(spec: &str) -> Result<Vec<i64>, String> {
    let seeds = if let Some((a, b)) = spec.split_once("..=") {
        let (a, b) = (number("--seeds", a)?, number("--seeds", b)?);
        if b < a {
            return Err("invalid --seeds range: end precedes start".into());
        }
        (a..=b).collect()
    } else if let Some((a, b)) = spec.split_once("..") {
        let (a, b) = (number("--seeds", a)?, number("--seeds", b)?);
        if b < a {
            return Err("invalid --seeds range: end precedes start".into());
        }
        (a..b).collect()
    } else {
        spec.split(',')
            .map(|s| number("--seeds", s))
            .collect::<Result<Vec<_>, _>>()?
    };
    if seeds.is_empty() {
        return Err("--seeds must select at least one seed".into());
    }
    Ok(seeds)
}
fn parse_args(args: impl IntoIterator<Item = String>) -> Result<Option<Options>, String> {
    let mut o = Options::default();
    let mut args = args.into_iter();
    while let Some(flag) = args.next() {
        if flag == "--help" || flag == "-h" {
            return Ok(None);
        }
        if flag == "--json" {
            o.json = true;
            continue;
        }
        if flag == "--zero-model" {
            o.zero_model = true;
            continue;
        }
        let value = args
            .next()
            .ok_or_else(|| format!("missing value for {flag}"))?;
        match flag.as_str() {
            "--catalog" => o.catalog = value.into(),
            "--model" => o.model = Some(value.into()),
            "--width" => o.width = number(&flag, &value)?,
            "--heads" => o.heads = number(&flag, &value)?,
            "--layers" => o.layers = number(&flag, &value)?,
            "--seeds" => o.seeds = parse_seeds(&value)?,
            "--character" => o.character = CharacterSelection::from_str(&value)?,
            "--ascension" => {
                o.ascension = number(&flag, &value)?;
                if o.ascension > 13 {
                    return Err("--ascension must be in 0..=13".into());
                }
            }
            "--categories" => {
                o.config.categories = value
                    .split(',')
                    .map(|s| match s {
                        "reward" => Ok(DecisionForkCategory::Reward),
                        "upgrade" => Ok(DecisionForkCategory::Upgrade),
                        "route" => Ok(DecisionForkCategory::Route),
                        "shop" => Ok(DecisionForkCategory::Shop),
                        _ => Err(format!("unknown category: {s}")),
                    })
                    .collect::<Result<_, _>>()?
            }
            "--pairing" => o.config.pairing = ForkPairingStrategy::from_str(&value)?,
            "--replicates" => o.config.replicates = number(&flag, &value)?,
            "--tactical-mode" => {
                o.config.tactical_mode = match value.as_str() {
                    "search" => ContinuationTacticalMode::Search,
                    "greedy_preview" => ContinuationTacticalMode::GreedyPreview,
                    _ => return Err(format!("invalid value for {flag}: {value}")),
                }
            }
            "--simulations" => o.config.simulations = number(&flag, &value)?,
            "--depth" => o.config.depth = number(&flag, &value)?,
            "--max-forks-per-run" => o.config.max_forks_per_run = Some(number(&flag, &value)?),
            "--max-forks-per-category" => {
                o.config.max_forks_per_category_per_run = Some(number(&flag, &value)?)
            }
            "--max-decisions" => o.config.max_decisions = number(&flag, &value)?,
            "--horizon-floors" => o.config.max_floors_after_fork = Some(number(&flag, &value)?),
            _ => return Err(format!("unknown flag: {flag}")),
        }
    }
    if o.model.is_some() && o.zero_model {
        return Err("--model and --zero-model cannot be combined".into());
    }
    Ok(Some(o))
}
fn summary(r: &ForkEvalReport) -> String {
    fn row(name: &str, s: &spire_core::ForkCategorySummary) -> String {
        let take_vs_skip = s
            .mean_chosen_vs_skip_progress_delta
            .map_or_else(|| "n/a".to_owned(), |value| format!("{value:.3}"));
        format!("{name}: forks={} pairs={} skip_pairs={} rollouts={} progress_delta={:.3} win_delta={:.3} floors_delta={:.3} better={} worse={} tied={} chosen_regret={:.3} take_vs_skip={}\n", s.forks, s.pairs, s.skip_pairs, s.evaluated_branch_rollouts, s.mean_progress_delta, s.mean_win_delta, s.mean_floors_delta, s.better_pairs, s.worse_pairs, s.tied_pairs, s.mean_chosen_regret, take_vs_skip)
    }
    let mut out = format!(
        "Cases: {}  Distinct seeds: {}\n",
        r.cases_evaluated, r.distinct_seeds
    );
    out.push_str(&row("overall", &r.overall));
    for (category, name) in [
        (DecisionForkCategory::Reward, "reward"),
        (DecisionForkCategory::Upgrade, "upgrade"),
        (DecisionForkCategory::Route, "route"),
        (DecisionForkCategory::Shop, "shop"),
    ] {
        out.push_str(&row(
            name,
            r.by_category
                .get(&category)
                .unwrap_or(&spire_core::ForkCategorySummary::default()),
        ));
    }
    out
}
fn run(o: Options) -> Result<(), String> {
    let text = fs::read_to_string(&o.catalog)
        .map_err(|e| format!("cannot read catalog {}: {e}", o.catalog.display()))?;
    let catalog =
        BoardGameCatalog::from_json(&text).map_err(|e| format!("invalid catalog JSON: {e}"))?;
    let model = if let Some(path) = o.model {
        CampaignModel::from_swc2_bytes(
            &fs::read(&path).map_err(|e| format!("cannot read model {}: {e}", path.display()))?,
        )?
    } else {
        CampaignModel::zero(o.width, o.heads, o.layers)?
    };
    let cases = o
        .seeds
        .into_iter()
        .map(|seed| CampaignForkCase {
            seed,
            character: o.character,
            ascension: o.ascension,
        })
        .collect::<Vec<_>>();
    let report = evaluate_campaigns_forks(catalog.into(), &model, &cases, &o.config)?;
    if o.json {
        println!(
            "{}",
            serde_json::to_string_pretty(&report).map_err(|e| e.to_string())?
        );
    } else {
        print!("{}", summary(&report));
    }
    Ok(())
}
fn main() -> ExitCode {
    match parse_args(env::args().skip(1)) {
        Ok(None) => {
            println!("{USAGE}");
            ExitCode::SUCCESS
        }
        Ok(Some(o)) => match run(o) {
            Ok(()) => ExitCode::SUCCESS,
            Err(e) => {
                eprintln!("error: {e}\n\n{USAGE}");
                ExitCode::FAILURE
            }
        },
        Err(e) => {
            eprintln!("error: {e}\n\n{USAGE}");
            ExitCode::FAILURE
        }
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn seed_specs() {
        assert_eq!(parse_seeds("0..4").unwrap(), vec![0, 1, 2, 3]);
        assert_eq!(parse_seeds("1..=3").unwrap(), vec![1, 2, 3]);
        assert_eq!(parse_seeds("2,5,9").unwrap(), vec![2, 5, 9]);
        for s in ["", "3..1", "x", "1,,2"] {
            assert!(parse_seeds(s).is_err());
        }
    }
    #[test]
    fn flags_defaults_overrides_and_errors() {
        let d = parse_args(Vec::<String>::new()).unwrap().unwrap();
        assert_eq!(d.width, 16);
        assert_eq!(d.seeds, vec![0, 1, 2, 3]);
        assert_eq!(d.config.pairing, ForkPairingStrategy::ChosenVsAlternatives);
        let a = [
            "--width",
            "32",
            "--seeds",
            "2,5",
            "--character",
            "watcher",
            "--json",
            "--pairing",
            "all_pairs",
        ]
        .into_iter()
        .map(str::to_owned);
        let p = parse_args(a).unwrap().unwrap();
        assert_eq!(p.width, 32);
        assert_eq!(p.seeds, vec![2, 5]);
        assert_eq!(p.character, CharacterSelection::Watcher);
        assert!(p.json);
        assert_eq!(p.config.pairing, ForkPairingStrategy::AllPairs);
        assert!(parse_args(["--wat".to_owned()]).is_err());
        assert!(parse_args(["--ascension".to_owned(), "14".to_owned()]).is_err());
    }
    #[test]
    fn human_summary_formats_full_and_empty_rows() {
        let mut report = ForkEvalReport {
            cases_evaluated: 2,
            distinct_seeds: 2,
            forks: vec![],
            by_category: Default::default(),
            overall: Default::default(),
        };
        report.by_category.insert(
            DecisionForkCategory::Reward,
            spire_core::ForkCategorySummary {
                forks: 3,
                pairs: 4,
                evaluated_branch_rollouts: 8,
                mean_progress_delta: 1.25,
                ..Default::default()
            },
        );
        let s = summary(&report);
        assert!(s.contains("Cases: 2  Distinct seeds: 2"));
        assert!(s.contains("reward: forks=3 pairs=4"));
        assert!(s.contains("upgrade: forks=0 pairs=0"));
        assert!(s.contains("progress_delta=1.250"));
        assert!(s.contains("take_vs_skip=n/a"));
        report.overall.mean_chosen_vs_skip_progress_delta = Some(0.125);
        assert!(summary(&report).contains("take_vs_skip=0.125"));
    }
}
