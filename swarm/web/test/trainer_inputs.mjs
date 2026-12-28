import { joinWords, sparseInputs } from "../tactical_trainer.mjs";

export function prepareTestInputs(inputs, schema) {
  const result = {};
  for (const [name, { type }] of Object.entries(schema.inputs)) {
    if (name !== "action_joins") result[name] = (type === "int32" ? Int32Array : Float32Array).from(inputs[name].flat(Infinity));
  }
  const batch = inputs.legal_mask.length;
  const actions = inputs.legal_mask[0].length;
  const entries = [];
  for (const [frame, rows] of inputs.action_joins.entries()) {
    for (const [action, slots] of rows.entries()) {
      for (const [entity, channels] of slots.entries()) {
        for (const [channel, weight] of channels.entries()) {
          if (weight) entries.push(frame * actions + action, entity, channel, weight);
        }
      }
    }
  }
  return sparseInputs({ ...result, batch, actions, entities: inputs.entity_mask[0].length,
    actors: inputs.actor_mask[0].length }, ...joinWords(entries));
}
