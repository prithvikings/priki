/**
 * Local-only Supabase Storage smoke test for Priki.
 * Required env: SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY, SUPABASE_SECRET_KEY
 * Run: bun run scripts/storage-smoke-test.ts
 */
const baseUrl = (process.env.SUPABASE_URL || "http://127.0.0.1:54321").replace(/\/$/, "");
const publishableKey = process.env.SUPABASE_PUBLISHABLE_KEY;
const secretKey = process.env.SUPABASE_SECRET_KEY;
if (!publishableKey || !secretKey) {
  console.error("Missing SUPABASE_PUBLISHABLE_KEY or SUPABASE_SECRET_KEY.");
  process.exit(1);
}
const bucket = "priki-private-media";
const runId = crypto.randomUUID().slice(0, 8);
const password = "Priki-Storage-Test-" + crypto.randomUUID() + "!";
const users = [
  { email: "storage-owner-" + runId + "@example.test", name: "Storage Test Owner" },
  { email: "storage-partner-" + runId + "@example.test", name: "Storage Test Partner" },
  { email: "storage-outsider-" + runId + "@example.test", name: "Storage Test Outsider" },
];
const createdUserIds: string[] = [];
let coupleId: string | null = null;
let memoryId: string | null = null;
let noteId: string | null = null;
let objectPath: string | null = null;
let noteObjectPath: string | null = null;
let ownerToken: string | null = null;

function makeHeaders(apiKey: string, bearer: string, extra?: HeadersInit): Headers {
  const headers = new Headers({
    apikey: apiKey,
    Authorization: "Bearer " + bearer,
  });
  new Headers(extra).forEach((value, key) => headers.set(key, value));
  return headers;
}
async function request(path: string, init: RequestInit = {}, apiKey?: string, bearer?: string): Promise<Response> {
  return fetch(baseUrl + path, {
    ...init,
    headers: makeHeaders(apiKey ?? publishableKey!, bearer ?? apiKey ?? publishableKey!, init.headers),
  });
}
async function expectOk(label: string, response: Response): Promise<void> {
  if (!response.ok) throw new Error(label + " failed (" + response.status + "): " + await response.text());
  console.log("PASS  " + label);
}
async function createUser(user: { email: string; name: string }): Promise<{ id: string; email: string }> {
  const response = await request("/auth/v1/admin/users", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      email: user.email, password, email_confirm: true,
      user_metadata: { display_name: user.name },
    }),
  }, secretKey, secretKey);
  await expectOk("Create " + user.name, response);
  const data = await response.json();
  createdUserIds.push(data.id);
  return { id: data.id, email: data.email };
}
async function signIn(email: string): Promise<{ access_token: string }> {
  const response = await request("/auth/v1/token?grant_type=password", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ email, password }),
  });
  await expectOk("Authenticate " + email, response);
  return await response.json();
}
async function rest(path: string, method: string, body: unknown, token: string): Promise<Response> {
  return request("/rest/v1/" + path, {
    method,
    headers: {
      "Content-Type": "application/json",
      Prefer: "return=representation",
    },
    body: body === undefined ? undefined : JSON.stringify(body),
  }, publishableKey, token);
}
async function storage(
  path: string,
  method: string,
  token: string,
  body?: BodyInit,
  upsert = false,
): Promise<Response> {
  return request("/storage/v1/object/" + bucket + "/" + path, {
    method,
    headers: body ? { "Content-Type": "image/jpeg", "x-upsert": String(upsert) } : {},
    body,
  }, publishableKey, token);
}
async function cleanup() {
  if (noteObjectPath) {
    try {
      await request("/storage/v1/object/" + bucket + "/" + noteObjectPath, { method: "DELETE" }, secretKey, secretKey);
    } catch {}
  }
  if (objectPath) {
    try {
      await request("/storage/v1/object/" + bucket + "/" + objectPath, { method: "DELETE" }, secretKey, secretKey);
    } catch {}
  }
  if (noteId) {
    try {
      await request("/rest/v1/love_notes?id=eq." + noteId, { method: "DELETE" }, secretKey, secretKey);
    } catch {}
  }
  if (memoryId) {
    try {
      await request("/rest/v1/memories?id=eq." + memoryId, { method: "DELETE" }, secretKey, secretKey);
    } catch {}
  }
  if (coupleId) {
    try {
      await request("/rest/v1/couples?id=eq." + coupleId, { method: "DELETE" }, secretKey, secretKey);
    } catch {}
  }
  for (const id of createdUserIds.reverse()) {
    try { await request("/auth/v1/admin/users/" + id, { method: "DELETE" }, secretKey, secretKey); } catch {}
  }
}
async function main() {
  console.log("Priki local Storage smoke test -> " + baseUrl);
  const created = await Promise.all(users.map(createUser));
  const sessions = await Promise.all(created.map(user => signIn(user.email)));
  ownerToken = sessions[0].access_token;

  const coupleResponse = await rest("rpc/create_couple", "POST", {}, ownerToken);
  await expectOk("Owner creates a couple", coupleResponse);
  coupleId = await coupleResponse.json();

  const inviteResponse = await rest("rpc/create_pairing_invitation", "POST", {}, ownerToken);
  await expectOk("Owner creates a pairing invitation", inviteResponse);
  const inviteRows = await inviteResponse.json();
  const inviteToken = inviteRows[0] && inviteRows[0].token;
  if (!inviteToken) throw new Error("Pairing invitation RPC returned no token.");

  const acceptResponse = await rest("rpc/accept_pairing_invitation", "POST", { p_token: inviteToken }, sessions[1].access_token);
  await expectOk("Partner accepts invitation", acceptResponse);

  const memoryResponse = await rest("memories", "POST", {
    couple_id: coupleId,
    title: "Storage smoke test",
    description: "Disposable record created by scripts/storage-smoke-test.ts",
    memory_date: new Date().toISOString().slice(0, 10),
  }, ownerToken);
  await expectOk("Owner creates a Memory record", memoryResponse);
  const memories = await memoryResponse.json();
  memoryId = memories[0] && memories[0].id;
  if (!memoryId) throw new Error("Memory insert returned no ID.");

  const assetId = crypto.randomUUID();
  objectPath = coupleId + "/" + created[0].id + "/" + assetId + ".jpg";

  // Tiny 1x1 JPEG. Insert metadata first because Storage reads require a metadata row.
  const jpegBase64 = "/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////2wBDAf//////////////////////////////////////////////////////////////////////////////////////wAARCAABAAEDASIAAhEBAxEB/8QAFQABAQAAAAAAAAAAAAAAAAAAAAb/xAAUEAEAAAAAAAAAAAAAAAAAAAAA/9oADAMBAAIQAxAAAAF//8QAFBABAAAAAAAAAAAAAAAAAAAAAP/aAAgBAQABBQJ//8QAFBEBAAAAAAAAAAAAAAAAAAAAAP/aAAgBAwEBPwF//8QAFBEBAAAAAAAAAAAAAAAAAAAAAP/aAAgBAgEBPwF//8QAFBABAAAAAAAAAAAAAAAAAAAAAP/aAAgBAQAGPwJ//8QAFBABAAAAAAAAAAAAAAAAAAAAAP/aAAgBAQABPyF//9oADAMBAAIAAwAAAB//xAAUEQEAAAAAAAAAAAAAAAAAAAAA/9oACAEDAQE/EB//xAAUEQEAAAAAAAAAAAAAAAAAAAAA/9oACAECAQE/EB//xAAUEAEAAAAAAAAAAAAAAAAAAAAA/9oACAEBAAE/EB//2Q==";
  const imageBytes = Uint8Array.from(atob(jpegBase64), c => c.charCodeAt(0));

  const metadataResponse = await rest("memory_media", "POST", {
    couple_id: coupleId, memory_id: memoryId, object_path: objectPath,
    mime_type: "image/jpeg", byte_size: imageBytes.byteLength, width: 1, height: 1,
  }, ownerToken);
  await expectOk("Owner creates media metadata", metadataResponse);

  const uploadResponse = await storage(objectPath, "POST", ownerToken, imageBytes);
  await expectOk("Owner uploads actual JPEG binary", uploadResponse);

  const ownerDownload = await storage(objectPath, "GET", ownerToken);
  await expectOk("Uploader downloads private image", ownerDownload);
  const ownerBytes = new Uint8Array(await ownerDownload.arrayBuffer());
  if (ownerBytes.byteLength !== imageBytes.byteLength || ownerBytes.some((byte, index) => byte !== imageBytes[index])) throw new Error("Uploader download differs from uploaded image bytes.");
  console.log("PASS  Uploader receives byte-for-byte identical image");

  const partnerDownload = await storage(objectPath, "GET", sessions[1].access_token);
  await expectOk("Active partner downloads shared image", partnerDownload);
  const partnerBytes = new Uint8Array(await partnerDownload.arrayBuffer());
  if (partnerBytes.byteLength !== imageBytes.byteLength || partnerBytes.some((byte, index) => byte !== imageBytes[index])) throw new Error("Partner download differs from uploaded image bytes.");
  console.log("PASS  Partner receives byte-for-byte identical image");

  const outsiderDownload = await storage(objectPath, "GET", sessions[2].access_token);
  if (outsiderDownload.ok) throw new Error("Outsider unexpectedly downloaded private image.");
  console.log("PASS  Outsider download rejected (" + outsiderDownload.status + ")");

  const outsiderPath = coupleId + "/" + created[2].id + "/" + crypto.randomUUID() + ".jpg";
  const outsiderUpload = await storage(outsiderPath, "POST", sessions[2].access_token, imageBytes);
  if (outsiderUpload.ok) throw new Error("Outsider unexpectedly uploaded into couple media.");
  console.log("PASS  Outsider upload rejected (" + outsiderUpload.status + ")");

  const deleteResponse = await storage(objectPath, "DELETE", ownerToken);
  await expectOk("Uploader deletes private image", deleteResponse);
  const afterDelete = await storage(objectPath, "GET", sessions[1].access_token);
  if (afterDelete.ok) throw new Error("Image remained downloadable after deletion.");
  console.log("PASS  Deleted Memory image is no longer downloadable (" + afterDelete.status + ")");

  // Love Note media follows its own lifecycle: private to the sender while a
  // draft, immutable after sending, visible to the recipient after delivery,
  // and historically readable after archival while its parent note exists.
  const noteResponse = await rest("love_notes", "POST", {
    couple_id: coupleId,
    recipient_id: created[1].id,
    title: "Storage lifecycle test",
    body: "Disposable Love Note created by the Storage smoke test.",
    status: "draft",
  }, ownerToken);
  await expectOk("Owner creates a draft Love Note", noteResponse);
  const notes = await noteResponse.json();
  noteId = notes[0] && notes[0].id;
  if (!noteId) throw new Error("Love Note insert returned no ID.");

  noteObjectPath = coupleId + "/" + created[0].id + "/" + crypto.randomUUID() + ".jpg";
  const noteMetadataResponse = await rest("love_note_media", "POST", {
    couple_id: coupleId,
    note_id: noteId,
    object_path: noteObjectPath,
    mime_type: "image/jpeg",
    byte_size: imageBytes.byteLength,
    width: 1,
    height: 1,
  }, ownerToken);
  await expectOk("Owner creates draft Love Note media metadata", noteMetadataResponse);

  const noteUpload = await storage(noteObjectPath, "POST", ownerToken, imageBytes);
  await expectOk("Owner uploads Love Note attachment", noteUpload);
  const noteOwnerDownload = await storage(noteObjectPath, "GET", ownerToken);
  await expectOk("Sender downloads draft Love Note attachment", noteOwnerDownload);

  const draftRecipientDownload = await storage(noteObjectPath, "GET", sessions[1].access_token);
  if (draftRecipientDownload.ok) throw new Error("Recipient unexpectedly accessed a draft Love Note attachment.");
  console.log("PASS  Recipient cannot download a draft Love Note attachment (" + draftRecipientDownload.status + ")");

  const overwriteDraft = await storage(noteObjectPath, "POST", ownerToken, imageBytes, true);
  await expectOk("Sender can replace attachment while Love Note is a draft", overwriteDraft);

  const sendNote = await rest("love_notes?id=eq." + noteId, "PATCH", { status: "sent" }, ownerToken);
  await expectOk("Sender transitions Love Note to sent", sendNote);

  const overwriteSent = await storage(noteObjectPath, "POST", ownerToken, imageBytes, true);
  if (overwriteSent.ok) throw new Error("Sender unexpectedly overwrote an attachment after sending the Love Note.");
  console.log("PASS  Sent Love Note attachment cannot be overwritten (" + overwriteSent.status + ")");

  const deleteSent = await storage(noteObjectPath, "DELETE", ownerToken);
  if (deleteSent.ok) throw new Error("Sender unexpectedly deleted an attachment after sending the Love Note.");
  console.log("PASS  Sent Love Note attachment cannot be deleted (" + deleteSent.status + ")");

  const sentRecipientDownload = await storage(noteObjectPath, "GET", sessions[1].access_token);
  if (sentRecipientDownload.ok) throw new Error("Recipient unexpectedly accessed an undelivered Love Note attachment.");
  console.log("PASS  Recipient cannot download a sent but undelivered attachment (" + sentRecipientDownload.status + ")");

  const deliveryResponse = await request("/rest/v1/rpc/deliver_love_note", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ p_note_id: noteId }),
  }, secretKey, secretKey);
  await expectOk("Trusted worker delivers Love Note", deliveryResponse);
  if (await deliveryResponse.json() !== true) throw new Error("Delivery RPC did not confirm the Love Note transition.");

  const deliveredRecipientDownload = await storage(noteObjectPath, "GET", sessions[1].access_token);
  await expectOk("Recipient downloads delivered Love Note attachment", deliveredRecipientDownload);
  const deliveredBytes = new Uint8Array(await deliveredRecipientDownload.arrayBuffer());
  if (deliveredBytes.byteLength !== imageBytes.byteLength || deliveredBytes.some((byte, index) => byte !== imageBytes[index])) {
    throw new Error("Recipient download differs from uploaded Love Note attachment bytes.");
  }
  console.log("PASS  Recipient receives byte-for-byte identical Love Note attachment");

  const archiveResponse = await rest("rpc/archive_couple", "POST", { p_couple_id: coupleId }, ownerToken);
  await expectOk("Owner archives the couple", archiveResponse);
  if (await archiveResponse.json() !== true) throw new Error("Archive RPC did not confirm archival.");

  const formerSenderDownload = await storage(noteObjectPath, "GET", ownerToken);
  await expectOk("Former sender retains historical attachment access after archival", formerSenderDownload);
  const formerRecipientDownload = await storage(noteObjectPath, "GET", sessions[1].access_token);
  await expectOk("Former recipient retains delivered attachment access after archival", formerRecipientDownload);
  const archivedOutsiderDownload = await storage(noteObjectPath, "GET", sessions[2].access_token);
  if (archivedOutsiderDownload.ok) throw new Error("Outsider unexpectedly accessed archived Love Note attachment.");
  console.log("PASS  Outsider remains blocked from archived Love Note attachment (" + archivedOutsiderDownload.status + ")");

  const parentDelete = await request("/rest/v1/love_notes?id=eq." + noteId, { method: "DELETE" }, secretKey, secretKey);
  await expectOk("Service role deletes Love Note parent record", parentDelete);
  const metadataCheck = await request("/rest/v1/love_note_media?object_path=eq." + encodeURIComponent(noteObjectPath) + "&select=id", {
    method: "GET",
  }, secretKey, secretKey);
  await expectOk("Service role verifies cascaded Love Note media metadata deletion", metadataCheck);
  const remainingMetadata = await metadataCheck.json();
  if (remainingMetadata.length !== 0) throw new Error("Love Note media metadata remained after parent deletion.");

  const afterParentDeleteSender = await storage(noteObjectPath, "GET", ownerToken);
  if (afterParentDeleteSender.ok) throw new Error("Attachment remained downloadable after its parent Love Note was deleted.");
  const afterParentDeleteRecipient = await storage(noteObjectPath, "GET", sessions[1].access_token);
  if (afterParentDeleteRecipient.ok) throw new Error("Recipient could download attachment after parent Love Note deletion.");
  console.log("PASS  Parent deletion removes attachment access for both former partners");
  console.log("\nAll Memory and Love Note Storage smoke-test checks passed.");
}
try {
  await main();
} catch (error) {
  console.error("\nStorage smoke test failed:");
  console.error(error);
  process.exitCode = 1;
} finally {
  console.log("\nCleaning up disposable test data...");
  await cleanup();
  console.log("Cleanup finished.");
}
