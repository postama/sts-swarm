use std::io::{BufRead, BufReader, BufWriter, Write};
use std::path::{Path, PathBuf};
use std::process::{Child, ChildStdin, ChildStdout, Command, Stdio};
use std::sync::{Mutex, MutexGuard, OnceLock};

use serde::de::DeserializeOwned;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

use super::consequence_schema::ConsequenceJson;

#[derive(Debug, Deserialize)]
struct OracleEnvelope {
    ok: bool,
    result: Option<Value>,
    error: Option<String>,
    kind: Option<String>,
}

#[derive(Debug, Clone, Deserialize, Serialize)]
pub struct CombatSummary {
    pub combat: Value,
    pub legal_actions: Vec<Value>,
    pub phase: String,
    pub turn: u64,
    pub outcome: String,
    pub rng_state: u64,
}

#[derive(Debug, Clone, Deserialize)]
pub struct StepResult {
    pub combat: Value,
    pub legal_actions: Vec<Value>,
    pub phase: String,
    pub turn: u64,
    pub outcome: String,
    pub rng_state: u64,
    pub trace_ops: Vec<String>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct PreviewTransitionResult {
    pub status: String,
    pub blocked_effect: Option<Value>,
    pub combat: Value,
    pub trace_ops: Vec<String>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct RolloutStep {
    pub action: Value,
    pub legal_actions_before: Vec<Value>,
    pub consequence: Option<ConsequenceJson>,
    pub after: CombatSummary,
    pub trace_ops: Vec<String>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct RolloutResult {
    pub steps: Vec<RolloutStep>,
    #[serde(rename = "final")]
    pub final_state: CombatSummary,
}

#[derive(Debug, Clone, Deserialize)]
pub struct StateStepResult {
    pub state: Value,
    pub trace_ops: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Default)]
pub struct CharacterCombatSpec {
    pub character: String,
    pub ascension: u8,
    pub encounter: String,
    pub seed: i64,
    pub burning_elite: bool,
    pub started: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub hp: Option<i64>,
    pub extra_cards: Vec<String>,
    pub extra_relics: Vec<String>,
    pub potions: Vec<String>,
    pub include_supply: bool,
}

impl CharacterCombatSpec {
    pub fn new(
        character: impl Into<String>,
        ascension: u8,
        encounter: impl Into<String>,
        seed: i64,
    ) -> Self {
        Self {
            character: character.into(),
            ascension,
            encounter: encounter.into(),
            seed,
            burning_elite: false,
            started: true,
            hp: None,
            extra_cards: Vec::new(),
            extra_relics: Vec::new(),
            potions: Vec::new(),
            include_supply: true,
        }
    }
}

/// Persistent stdin/stdout NDJSON bridge to the unmodified Elixir `:spire` oracle.
pub struct ElixirOracle {
    child: Child,
    stdin: BufWriter<ChildStdin>,
    stdout: BufReader<ChildStdout>,
}

static SHARED_ORACLE: OnceLock<Mutex<ElixirOracle>> = OnceLock::new();

impl ElixirOracle {
    pub fn repo_root() -> PathBuf {
        Path::new(env!("CARGO_MANIFEST_DIR"))
            .ancestors()
            .nth(3)
            .expect("CARGO_MANIFEST_DIR should be <repo>/rust/crates/spire_core")
            .to_path_buf()
    }

    /// Returns a guard to the single serialized `mix run` Elixir oracle process for this test binary.
    pub fn shared() -> MutexGuard<'static, ElixirOracle> {
        SHARED_ORACLE
            .get_or_init(|| Mutex::new(Self::spawn()))
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
    }

    fn spawn() -> Self {
        let root = Self::repo_root();
        let sim_dir = root.join("sim");
        let script = Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("tests")
            .join("elixir_oracle.exs");

        let mut child = Command::new("mix")
            .arg("run")
            .arg(&script)
            .current_dir(&sim_dir)
            .env("MIX_OS_CONCURRENCY_LOCK", "0")
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::inherit())
            .spawn()
            .unwrap_or_else(|err| {
                panic!(
                    "failed to spawn Elixir oracle (`mix run {}` in {}): {err}",
                    script.display(),
                    sim_dir.display()
                )
            });

        let stdin = BufWriter::new(child.stdin.take().expect("oracle stdin"));
        let stdout = BufReader::new(child.stdout.take().expect("oracle stdout"));
        let mut oracle = Self {
            child,
            stdin,
            stdout,
        };
        let ping: Value = oracle.call(&json!({"op": "ping"}));
        assert_eq!(ping["schema_version"], 1);
        oracle
    }

    pub fn call<T: DeserializeOwned>(&mut self, req: &Value) -> T {
        let line = serde_json::to_string(req).expect("serialize oracle request");
        writeln!(self.stdin, "{line}").expect("write oracle request");
        self.stdin.flush().expect("flush oracle request");

        let mut resp_line = String::new();
        let bytes = self
            .stdout
            .read_line(&mut resp_line)
            .expect("read oracle response");
        assert!(bytes > 0, "Elixir oracle closed stdout unexpectedly");

        let env: OracleEnvelope =
            serde_json::from_str(&resp_line).expect("parse oracle envelope JSON");
        if !env.ok {
            panic!(
                "Elixir oracle error ({}): {}",
                env.kind.unwrap_or_default(),
                env.error.unwrap_or_default()
            );
        }
        serde_json::from_value(env.result.expect("missing oracle result"))
            .expect("decode oracle result")
    }

    pub fn validate_codec(&mut self, kind: &str, doc: &Value) -> Value {
        let mut res: Value = self.call(&json!({
            "op": "validate_codec",
            "kind": kind,
            "doc": doc,
        }));
        res["doc"].take()
    }

    pub fn build_character_combat(&mut self, spec: &CharacterCombatSpec) -> CombatSummary {
        let mut req = serde_json::to_value(spec).expect("serialize spec");
        req["op"] = Value::String("build_character_combat".to_owned());
        self.call(&req)
    }

    pub fn build_combat_test_fixture(
        &mut self,
        seed: i64,
        hp: i64,
        initial_block: Option<i64>,
        started: bool,
    ) -> CombatSummary {
        self.call(&json!({
            "op": "build_combat_test_fixture",
            "seed": seed,
            "hp": hp,
            "initial_block": initial_block,
            "started": started,
        }))
    }

    pub fn legal_actions(&mut self, combat: &Value) -> Vec<Value> {
        #[derive(Deserialize)]
        struct Resp {
            legal_actions: Vec<Value>,
        }
        let resp: Resp = self.call(&json!({
            "op": "legal_actions",
            "combat": combat,
        }));
        resp.legal_actions
    }

    pub fn start(&mut self, combat: &Value) -> StepResult {
        self.call(&json!({
            "op": "start",
            "combat": combat,
        }))
    }

    pub fn step(&mut self, combat: &Value, action: &Value) -> StepResult {
        self.call(&json!({
            "op": "step",
            "combat": combat,
            "action": action,
        }))
    }

    pub fn resume_run_item(&mut self, combat: &Value) -> StepResult {
        self.call(&json!({
            "op": "resume_run_item",
            "combat": combat,
        }))
    }

    pub fn preview_transition(
        &mut self,
        combat: &Value,
        action: &Value,
    ) -> PreviewTransitionResult {
        self.call(&json!({
            "op": "preview_transition",
            "combat": combat,
            "action": action,
        }))
    }

    pub fn preview_consequence(&mut self, combat: &Value, action: &Value) -> ConsequenceJson {
        #[derive(Deserialize)]
        struct Resp {
            consequence: ConsequenceJson,
        }
        let resp: Resp = self.call(&json!({
            "op": "preview_consequence",
            "combat": combat,
            "action": action,
        }));
        resp.consequence
    }

    pub fn rollout(
        &mut self,
        combat: &Value,
        max_steps: usize,
        policy: &str,
        seed: i64,
        include_consequence: bool,
    ) -> RolloutResult {
        self.call(&json!({
            "op": "rollout",
            "combat": combat,
            "max_steps": max_steps,
            "policy": policy,
            "seed": seed,
            "include_consequence": include_consequence,
        }))
    }

    pub fn state_run_program(
        &mut self,
        state: &Value,
        rule: &Value,
        combat: bool,
        catalog: Option<&Value>,
    ) -> StateStepResult {
        self.call(&json!({
            "op": "state_run_program",
            "state": state,
            "rule": rule,
            "combat": combat,
            "catalog": catalog,
        }))
    }

    pub fn state_card_play(
        &mut self,
        state: &Value,
        catalog: &Value,
        owner: &str,
        action: &Value,
    ) -> StateStepResult {
        self.call(&json!({
            "op": "state_card_play",
            "state": state,
            "catalog": catalog,
            "owner": owner,
            "action": action,
        }))
    }

    pub fn state_resolve_choice(
        &mut self,
        state: &Value,
        selected: &Value,
        combat: bool,
        catalog: Option<&Value>,
    ) -> StateStepResult {
        self.call(&json!({
            "op": "state_resolve_choice",
            "state": state,
            "selected": selected,
            "combat": combat,
            "catalog": catalog,
        }))
    }

    pub fn state_resolve_reaction(
        &mut self,
        state: &Value,
        id: u64,
        combat: bool,
        catalog: Option<&Value>,
    ) -> StateStepResult {
        self.call(&json!({
            "op": "state_resolve_reaction",
            "state": state,
            "id": id,
            "combat": combat,
            "catalog": catalog,
        }))
    }
}

impl Drop for ElixirOracle {
    fn drop(&mut self) {
        let _ = self.stdin.flush();
        let _ = self.child.wait();
    }
}
