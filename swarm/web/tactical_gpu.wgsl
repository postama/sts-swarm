struct Command { words: array<vec4<u32>, 4> }
@group(0) @binding(0) var<storage, read_write> values: array<f32>;
@group(0) @binding(1) var<storage, read_write> grads: array<f32>;
@group(0) @binding(2) var<storage, read> data: array<u32>;
@group(0) @binding(3) var<uniform> command: Command;
fn arg(i: u32) -> u32 { return command.words[i / 4][i % 4]; }
fn invocation(id: vec3<u32>) -> u32 { return id.x + id.y * arg(15); }
fn number(i: u32) -> f32 { return bitcast<f32>(data[i]); }
fn floatArg(i: u32) -> f32 { return bitcast<f32>(arg(i)); }

@compute @workgroup_size(64)
fn loadInput(@builtin(global_invocation_id) id: vec3<u32>) {
  let index = invocation(id);
  if (index < arg(0)) { values[arg(1) + index] = number(arg(2) + index); }
}

// Route table rows contain a destination span and a list of locally aligned
// source spans. Reverse tables transpose the links and avoid float atomics.
fn route(i: u32, backward: bool) {
  if (i >= arg(0)) { return; }
  let lane = i % arg(1);
  let header = arg(2) + (i / arg(1)) * 4;
  if (lane >= data[header + 1]) { return; }
  let destination = data[header] + lane;
  var result = 0.0;
  for (var j = data[header + 2]; j < data[header + 3]; j += 2) {
    let link = arg(3) + j;
    let source = data[link] + lane;
    let weight = number(link + 1);
    if (backward) { result += grads[source] * weight; }
    else { result += values[source] * weight; }
  }
  if (backward) { grads[destination] += result; }
  else { values[destination] = result; }
}
@compute @workgroup_size(64)
fn routeForward(@builtin(global_invocation_id) id: vec3<u32>) {
  route(invocation(id), false);
}
@compute @workgroup_size(64)
fn routeBackward(@builtin(global_invocation_id) id: vec3<u32>) {
  route(invocation(id), true);
}

// Dense arguments are rows, input width, output width, input, kernel, bias,
// output, and whether the layer has a tanh activation.
fn denseGradient(i: u32) -> f32 {
  let y = values[arg(6) + i];
  return grads[arg(6) + i] * select(1.0, 1.0 - y * y, arg(7) != 0);
}
@compute @workgroup_size(64)
fn denseForward(@builtin(global_invocation_id) id: vec3<u32>) {
  let index = invocation(id);
  let columns = arg(2);
  if (index >= arg(0) * columns) { return; }
  let row = index / columns;
  let col = index % columns;
  var sum = 0.0;
  for (var i = 0u; i < arg(1); i++) {
    sum += values[arg(3) + row * arg(1) + i] * values[arg(4) + i * columns + col];
  }
  let y = sum + values[arg(5) + col];
  if (arg(7) == 0) {
    values[arg(6) + index] = y;
  } else {
    // Float32 tanh already rounds to ±1 at ±10. Limit the intrinsic's
    // input because Metal can return a non-finite result for large values.
    values[arg(6) + index] = select(tanh(clamp(y, -10.0, 10.0)), sign(y), abs(y) >= 10.0);
  }
}
@compute @workgroup_size(64)
fn denseInputGradient(@builtin(global_invocation_id) id: vec3<u32>) {
  let index = invocation(id);
  let inputWidth = arg(1);
  let columns = arg(2);
  if (index >= arg(0) * inputWidth) { return; }
  let row = index / inputWidth;
  let col = index % inputWidth;
  var sum = 0.0;
  for (var j = 0u; j < columns; j++) {
    sum += values[arg(4) + col * columns + j] * denseGradient(row * columns + j);
  }
  grads[arg(3) + index] += sum;
}
@compute @workgroup_size(64)
fn denseParameterGradient(@builtin(global_invocation_id) id: vec3<u32>) {
  let index = invocation(id);
  let columns = arg(2);
  let inputRow = index / columns;
  let column = index % columns;
  if (inputRow > arg(1)) { return; }
  let bias = inputRow == arg(1);
  var sum = 0.0;
  for (var row = 0u; row < arg(0); row++) {
    var x = 1.0;
    if (!bias) { x = values[arg(3) + row * arg(1) + inputRow]; }
    sum += x * denseGradient(row * columns + column);
  }
  let dest = select(arg(4) + index, arg(5) + column, bias);
  grads[dest] += sum;
}

// Each mechanics group is a contiguous range of tokens, possibly empty.
fn tokenWeight(token: u32) -> f32 {
  return exp(clamp(values[arg(4) + token], -10.0, 10.0));
}
@compute @workgroup_size(64)
fn mechanicsPool(@builtin(global_invocation_id) id: vec3<u32>) {
  let index = invocation(id);
  let width = arg(2);
  if (index >= arg(0) * width) { return; }
  let group = index / width;
  let col = index % width;
  var total = 0.0;
  var sum = 0.0;
  for (var t = data[arg(5) + group]; t < data[arg(5) + group + 1]; t++) {
    let weight = tokenWeight(t);
    total += weight;
    sum += weight * values[arg(3) + t * width + col];
  }
  values[arg(7) + index] = sum / max(total, 1e-9);
  if (col == 0) { values[arg(8) + group] = total; }
}
@compute @workgroup_size(64)
fn mechanicsGradient(@builtin(global_invocation_id) id: vec3<u32>) {
  let index = invocation(id);
  if (index >= arg(1)) { return; }
  let group = data[arg(6) + index];
  let width = arg(2);
  let weight = tokenWeight(index) / values[arg(8) + group];
  let score = values[arg(4) + index];
  var scoreGradient = 0.0;
  for (var j = 0u; j < width; j++) {
    let token = index * width + j;
    let pool = arg(7) + group * width + j;
    let dx = weight * grads[pool];
    grads[arg(3) + token] += dx;
    scoreGradient += dx * (values[arg(3) + token] - values[pool]);
  }
  if (score >= -10.0 && score <= 10.0) { grads[arg(4) + index] += scoreGradient; }
}

// RMSNorm arguments are rows, width, input, gamma, output, inverse RMS.
@compute @workgroup_size(64)
fn rmsInverse(@builtin(global_invocation_id) id: vec3<u32>) {
  let index = invocation(id);
  if (index >= arg(0)) { return; }
  var sum = 0.0;
  for (var j = 0u; j < arg(1); j++) {
    let x = values[arg(2) + index * arg(1) + j];
    sum += x * x;
  }
  values[arg(5) + index] = inverseSqrt(sum / f32(arg(1)) + 1e-6);
}
@compute @workgroup_size(64)
fn rmsForward(@builtin(global_invocation_id) id: vec3<u32>) {
  let index = invocation(id);
  if (index >= arg(0) * arg(1)) { return; }
  values[arg(4) + index] = values[arg(2) + index] * values[arg(5) + index / arg(1)]
    * values[arg(3) + index % arg(1)];
}
@compute @workgroup_size(64)
fn rmsInputGradient(@builtin(global_invocation_id) id: vec3<u32>) {
  let index = invocation(id);
  let width = arg(1);
  if (index >= arg(0) * width) { return; }
  let row = index / width;
  let scale = values[arg(5) + row];
  var dot = 0.0;
  for (var j = 0u; j < width; j++) {
    let cell = row * width + j;
    dot += grads[arg(4) + cell] * values[arg(3) + j] * values[arg(2) + cell];
  }
  let correction = dot * scale * scale / f32(width);
  grads[arg(2) + index] += scale * (grads[arg(4) + index] * values[arg(3) + index % width]
    - values[arg(2) + index] * correction);
}
@compute @workgroup_size(64)
fn rmsParameterGradient(@builtin(global_invocation_id) id: vec3<u32>) {
  let index = invocation(id);
  let width = arg(1);
  if (index >= width) { return; }
  var sum = 0.0;
  for (var row = 0u; row < arg(0); row++) {
    let cell = row * width + index;
    sum += grads[arg(4) + cell] * values[arg(2) + cell] * values[arg(5) + row];
  }
  grads[arg(3) + index] += sum;
}

// Attention pads only the score matrices within a minibatch. Entity tensors
// stay compact. Frame starts and the entity-to-frame map delimit every board.
struct Pair { base: u32, count: u32, head: u32, query: u32, key: u32 }
fn attentionPair(i: u32) -> Pair {
  let maxEntities = arg(3);
  let frame = i / (arg(2) * maxEntities * maxEntities);
  let base = data[arg(4) + frame];
  return Pair(base, data[arg(4) + frame + 1] - base,
    (i / (maxEntities * maxEntities)) % arg(2), (i / maxEntities) % maxEntities, i % maxEntities);
}
fn pairCount() -> u32 { return arg(0) * arg(2) * arg(3) * arg(3); }
fn attentionRow(frame: u32, head: u32, query: u32) -> u32 {
  return ((frame * arg(2) + head) * arg(3) + query) * arg(3);
}
@compute @workgroup_size(64)
fn attentionScores(@builtin(global_invocation_id) id: vec3<u32>) {
  let index = invocation(id);
  if (index >= pairCount()) { return; }
  let pair = attentionPair(index);
  if (pair.query >= pair.count || pair.key >= pair.count) { return; }
  let width = arg(1);
  let depth = width / arg(2);
  let q = arg(6) + (pair.base + pair.query) * width + pair.head * depth;
  let k = arg(7) + (pair.base + pair.key) * width + pair.head * depth;
  var dot = 0.0;
  for (var j = 0u; j < depth; j++) { dot += values[q + j] * values[k + j]; }
  values[arg(9) + index] = dot * inverseSqrt(f32(depth));
}
@compute @workgroup_size(64)
fn attentionWeights(@builtin(global_invocation_id) id: vec3<u32>) {
  let index = invocation(id);
  if (index >= pairCount()) { return; }
  let pair = attentionPair(index);
  if (pair.query >= pair.count || pair.key >= pair.count) { return; }
  let row = index - pair.key;
  var highest = -3.402823e38;
  for (var k = 0u; k < pair.count; k++) { highest = max(highest, values[arg(9) + row + k]); }
  var total = 0.0;
  for (var k = 0u; k < pair.count; k++) { total += exp(values[arg(9) + row + k] - highest); }
  values[arg(10) + index] = exp(values[arg(9) + index] - highest) / total;
}
@compute @workgroup_size(64)
fn attentionMix(@builtin(global_invocation_id) id: vec3<u32>) {
  let index = invocation(id);
  let width = arg(1);
  let entity = index / width;
  if (entity >= data[arg(4) + arg(0)]) { return; }
  let column = index % width;
  let frame = data[arg(5) + entity];
  let base = data[arg(4) + frame];
  let count = data[arg(4) + frame + 1] - base;
  let row = attentionRow(frame, column / (width / arg(2)), entity - base);
  var sum = 0.0;
  for (var k = 0u; k < count; k++) {
    sum += values[arg(10) + row + k] * values[arg(8) + (base + k) * width + column];
  }
  values[arg(11) + index] = sum;
}
@compute @workgroup_size(64)
fn attentionScoreGradient(@builtin(global_invocation_id) id: vec3<u32>) {
  let index = invocation(id);
  if (index >= pairCount()) { return; }
  let pair = attentionPair(index);
  if (pair.query >= pair.count || pair.key >= pair.count) { return; }
  let width = arg(1);
  let depth = width / arg(2);
  let q = (pair.base + pair.query) * width + pair.head * depth;
  let k = (pair.base + pair.key) * width + pair.head * depth;
  var dot = 0.0;
  for (var j = 0u; j < depth; j++) {
    dot += grads[arg(11) + q + j] * (values[arg(8) + k + j] - values[arg(11) + q + j]);
  }
  grads[arg(9) + index] = values[arg(10) + index] * dot * inverseSqrt(f32(depth));
}
@compute @workgroup_size(64)
fn attentionGradient(@builtin(global_invocation_id) id: vec3<u32>) {
  let index = invocation(id);
  let width = arg(1);
  let entity = index / width;
  if (entity >= data[arg(4) + arg(0)]) { return; }
  let column = index % width;
  let frame = data[arg(5) + entity];
  let base = data[arg(4) + frame];
  let count = data[arg(4) + frame + 1] - base;
  let head = column / (width / arg(2));
  let localEntity = entity - base;
  let row = attentionRow(frame, head, localEntity);
  var dq = 0.0;
  var dk = 0.0;
  var dv = 0.0;
  for (var other = 0u; other < count; other++) {
    let opposite = attentionRow(frame, head, other) + localEntity;
    let otherIndex = (base + other) * width + column;
    dq += grads[arg(9) + row + other] * values[arg(7) + otherIndex];
    dk += grads[arg(9) + opposite] * values[arg(6) + otherIndex];
    dv += values[arg(10) + opposite] * grads[arg(11) + otherIndex];
  }
  grads[arg(6) + index] += dq;
  grads[arg(7) + index] += dk;
  grads[arg(8) + index] += dv;
}

// One policy and value loss per board. The policy target can have zero mass
// on some legal actions. The value head uses sigmoid and weighted MSE.
@compute @workgroup_size(64)
fn objective(@builtin(global_invocation_id) id: vec3<u32>) {
  let frame = invocation(id);
  if (frame >= arg(0)) { return; }
  let start = data[arg(1) + frame];
  let end = data[arg(1) + frame + 1];
  var highest = -3.402823e38;
  var total = 0.0;
  var mass = 0.0;
  for (var a = start; a < end; a++) { highest = max(highest, values[arg(3) + a]); }
  for (var a = start; a < end; a++) {
    total += exp(values[arg(3) + a] - highest);
    mass += number(arg(2) + a + frame * 2);
  }
  let logTotal = highest + log(total);
  var loss = 0.0;
  for (var a = start; a < end; a++) {
    let logit = values[arg(3) + a];
    let probability = number(arg(2) + a + frame * 2);
    loss += probability * (logTotal - logit);
    if (arg(6) != 0) { grads[arg(3) + a] = exp(logit - highest) / total * mass - probability; }
  }
  for (var j = 0u; j < 2; j++) {
    let index = arg(4) + frame * 2 + j;
    let predicted = 1.0 / (1.0 + exp(-values[index]));
    let difference = predicted - number(arg(2) + end + frame * 2 + j);
    loss += 2.0 * difference * difference;
    if (arg(6) != 0) { grads[index] = 4.0 * difference * predicted * (1.0 - predicted); }
  }
  values[arg(5) + frame] = loss;
}
@compute @workgroup_size(1)
fn accumulateLoss() {
  var total = values[arg(2)];
  for (var i = 0u; i < arg(0); i++) { total += values[arg(1) + i]; }
  values[arg(2)] = total;
}

var<workgroup> squares: array<f32, 64>;
@compute @workgroup_size(64)
fn clipGradient(@builtin(local_invocation_index) i: u32) {
  var total = 0.0;
  for (var j = i; j < arg(0); j += 64) { total += grads[j] * grads[j]; }
  squares[i] = total;
  workgroupBarrier();
  for (var stride = 32u; stride > 0; stride /= 2) {
    if (i < stride) { squares[i] += squares[i + stride]; }
    workgroupBarrier();
  }
  if (i == 0) {
    let scale = floatArg(1);
    let norm = sqrt(squares[0]) * scale;
    values[arg(2)] = scale * min(1.0, 5.0 / max(1e-20, norm));
  }
}
@compute @workgroup_size(64)
fn adam(@builtin(global_invocation_id) id: vec3<u32>) {
  let i = invocation(id);
  let size = arg(0);
  if (i >= size) { return; }
  let gradient = grads[i] * values[arg(2)];
  let first = 0.9 * values[size + i] + 0.1 * gradient;
  let second = 0.999 * values[size * 2 + i] + 0.001 * gradient * gradient;
  values[size + i] = first;
  values[size * 2 + i] = second;
  values[i] -= floatArg(3) * (first / floatArg(4)) / (sqrt(second / floatArg(5)) + 1e-8);
}
