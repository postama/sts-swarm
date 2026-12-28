export async function verifyAdminMessage(controlVm, message, authority) {
  const result = await controlVm.controlCall(["verify_admin", message, authority.room, authority.publicHex]);
  if (!result?.ok) throw new Error(result?.error ?? "invalid_admin_signature");
}
