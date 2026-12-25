// verify_jwt = false is REQUIRED: the Authorization bearer is an opaque DB session, not a Supabase JWT.
import { parseRoomCapabilities, hasRoomCapability, isClassAdmin } from '../_shared/capabilities.ts';
import type { RoomCapability } from '../_shared/capabilities.ts';
export type Rpc = (name: string, args: Record<string, unknown>) => Promise<unknown>;
export type StorageApi = {
  createSignedUploadUrl(path: string): Promise<{ token: string; path?: string }>;
  createSignedUrl(path: string, expiresIn: number, bucket?: string): Promise<{ signedUrl: string }>;
  download(path: string): Promise<{ bytes: Uint8Array; size: number; contentType: string | null }>;
};
export type Dependencies = { rpc: Rpc; storage?: StorageApi };
const headers = {
  'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info',
  'Access-Control-Max-Age': '86400', 'Cache-Control': 'no-store',
  'Content-Type': 'application/json; charset=utf-8', 'X-Content-Type-Options': 'nosniff',
};
const json = (status: number, value: unknown) => new Response(JSON.stringify(value), { status, headers });

type RecordValue = Record<string, unknown>;
const object = (value: unknown): value is RecordValue => !!value && typeof value === 'object' && !Array.isArray(value);
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const ACCOUNT_ID = /^267341[0-9]{8}$/;
const MAX_BODY = 65536;
class Failure extends Error {
  status: number;
  code: string;
  constructor(status: number, code: string) { super(code); this.status = status; this.code = code; }
}
const invalid = (): never => { throw new Failure(400, 'invalid_arguments'); };
const fail = (status: number, code: string): never => { throw new Failure(status, code); };
function exact(value: unknown, fields: readonly string[]): RecordValue {
  if (!object(value) || Object.keys(value).some((key) => !fields.includes(key))) return invalid();
  return value;
}
function uuid(value: unknown): string {
  if (typeof value !== 'string' || !UUID.test(value)) return invalid();
  return value;
}
function boolean(value: unknown, fallback?: boolean): boolean {
  if (value === undefined && fallback !== undefined) return fallback;
  if (typeof value !== 'boolean') return invalid();
  return value;
}
function integer(value: unknown, min: number, max: number): number {
  if (typeof value !== 'number' || !Number.isSafeInteger(value) || value < min || value > max) return invalid();
  return value;
}
function cursor(value: unknown): string | null {
  if (value == null) return null;
  if (typeof value !== 'string' || !value.length || value.length > 2048) return invalid();
  return value;
}
function date(value: unknown): string {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value) || value.startsWith('0000')) return invalid();
  const time = Date.parse(`${value}T00:00:00Z`);
  if (!Number.isFinite(time) || new Date(time).toISOString().slice(0, 10) !== value) return invalid();
  return value;
}
const DAY = 86400000;
function civil(time: number): string {
  const value = new Date(time).toISOString();
  if (!/^\d{4}-/.test(value) || value.startsWith('0000')) return invalid();
  return value.slice(0, 10);
}
function calendarWindow(data: RecordValue) {
  let start: string;
  let end: string;
  const view = data.view === undefined ? 'range' : data.view;
  if (view === 'range') {
    if ('anchor_date' in data) return invalid();
    start = date(data.start_date); end = date(data.end_date);
  } else if (view === 'day' || view === 'week' || view === 'month') {
    if ('start_date' in data || 'end_date' in data) return invalid();
    const anchor = date(data.anchor_date);
    const time = Date.parse(`${anchor}T00:00:00Z`);
    if (view === 'day') { start = anchor; end = civil(time + DAY); }
    else if (view === 'week') {
      const monday = time - ((new Date(time).getUTCDay() + 6) % 7) * DAY;
      start = civil(monday); end = civil(monday + 7 * DAY);
    } else {
      const first = new Date(`${anchor.slice(0, 7)}-01T00:00:00Z`);
      start = civil(first.getTime()); first.setUTCMonth(first.getUTCMonth() + 1); end = civil(first.getTime());
    }
  } else return invalid();
  const width = (Date.parse(`${end}T00:00:00Z`) - Date.parse(`${start}T00:00:00Z`)) / DAY;
  if (width <= 0 || width > 93) return invalid();
  return { p_start_date: start, p_end_date: end };
}
function pagination(data: RecordValue, include: string) {
  return { p_limit: integer(data.limit === undefined ? 50 : data.limit, 1, 50),
    p_cursor: cursor(data.cursor), [`p_${include}`]: boolean(data[include], false) };
}
function listEnvelope(value: unknown, key: string, roomId: string, limit: number): RecordValue {
  const result = unwrap(value);
  const rows = result[key];
  const caps = parseRoomCapabilities(result.capabilities);
  if (!Array.isArray(rows) || !Number.isSafeInteger(result.total_count) || (result.total_count as number) < rows.length ||
      !caps || !hasRoomCapability(caps, 'can_read') || !(result.next_cursor === null || typeof result.next_cursor === 'string' && result.next_cursor.length > 0 && result.next_cursor.length <= 2048)) return fail(502, 'unavailable');
  if (rows.length > limit) return fail(502, 'unavailable');
  const singular: Record<string, string> = { events: 'event', notices: 'notice', materials: 'material' };
  const ids = new Set<string>();
  for (const row of rows) {
    recordEnvelope({ [singular[key]]: row }, singular[key], roomId);
    const id = (row as RecordValue).id as string;
    if (ids.has(id.toLowerCase())) return fail(502, 'unavailable');
    ids.add(id.toLowerCase());
  }
  return { [key]: rows, next_cursor: result.next_cursor, total_count: result.total_count, capabilities: caps };
}
const EVENT_KINDS = ['aula', 'atividade', 'avaliacao', 'academico', 'feriado', 'sabado_letivo', 'ferias', 'recesso', 'reuniao', 'evento'];
function text(value: unknown, max: number, required = false): string {
  if (typeof value !== 'string' || value.length > max || required && !value.trim() || value.includes('\u0000')) return invalid();
  return value;
}
function enumValue(value: unknown, values: readonly string[]): string {
  if (typeof value !== 'string' || !values.includes(value)) return invalid();
  return value;
}
function subject(value: unknown): string | null { return value == null ? null : uuid(value); }
function instant(value: unknown): string {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}T(?:[01]\d|2[0-3]):[0-5]\d:[0-5]\d(?:\.\d{1,6})?(?:Z|[+-](?:[01]\d|2[0-3]):[0-5]\d)$/.test(value)) return invalid();
  date(value.slice(0, 10));
  if (!Number.isFinite(Date.parse(value))) return invalid();
  return value;
}
function instantMicros(value: string): bigint {
  const fraction = /\.(\d{1,6})(?=Z|[+-])/.exec(value)?.[1] ?? '';
  const seconds = Date.parse(value.replace(/\.\d{1,6}(?=Z|[+-])/, ''));
  return BigInt(seconds) * 1000n + BigInt(fraction.padEnd(6, '0'));
}
function timezone(value: unknown): string {
  const zone = text(value, 100, true);
  if (zone !== 'UTC' && !/^[A-Za-z_]+\/[A-Za-z0-9_+/-]+$/.test(zone)) return invalid();
  try { new Intl.DateTimeFormat('en', { timeZone: zone }).format(0); }
  catch { return invalid(); }
  return zone;
}
function identityField(input: RecordValue): RecordValue { return 'id' in input ? { id: uuid(input.id) } : {}; }
function event(input: unknown): RecordValue {
  const value = exact(input, ['id', 'subject_id', 'title', 'description', 'kind', 'all_day', 'start_date', 'end_date_exclusive', 'starts_at', 'ends_at', 'timezone', 'location', 'status']);
  const allDay = boolean(value.all_day);
  const result: RecordValue = { ...identityField(value), subject_id: subject(value.subject_id), title: text(value.title, 160, true),
    description: text(value.description === undefined ? '' : value.description, 8000), kind: enumValue(value.kind, EVENT_KINDS), all_day: allDay,
    timezone: timezone(value.timezone), location: text(value.location === undefined ? '' : value.location, 500), status: enumValue(value.status, ['draft', 'published', 'cancelled']) };
  let start: bigint; let end: bigint;
  if (allDay) {
    if ('starts_at' in value || 'ends_at' in value) return invalid();
    result.start_date = date(value.start_date); result.end_date_exclusive = date(value.end_date_exclusive);
    start = BigInt(Date.parse(`${result.start_date}T00:00:00Z`)) * 1000n;
    end = BigInt(Date.parse(`${result.end_date_exclusive}T00:00:00Z`)) * 1000n;
  } else {
    if ('start_date' in value || 'end_date_exclusive' in value) return invalid();
    result.starts_at = instant(value.starts_at); result.ends_at = instant(value.ends_at);
    start = instantMicros(result.starts_at as string); end = instantMicros(result.ends_at as string);
  }
  if (end <= start || end - start > BigInt(93 * DAY) * 1000n) return invalid();
  return result;
}
function notice(input: unknown): RecordValue {
  const value = exact(input, ['id', 'subject_id', 'title', 'body', 'pinned', 'status', 'publish_at', 'expires_at']);
  const publishAt = value.publish_at == null ? null : instant(value.publish_at);
  const expiresAt = value.expires_at == null ? null : instant(value.expires_at);
  if (publishAt && expiresAt && instantMicros(expiresAt) <= instantMicros(publishAt)) return invalid();
  return { ...identityField(value), subject_id: subject(value.subject_id), title: text(value.title, 160, true),
    body: text(value.body, 8000, true), pinned: boolean(value.pinned), status: enumValue(value.status, ['draft', 'published', 'archived']),
    publish_at: publishAt, expires_at: expiresAt };
}
function httpsUrl(value: unknown): string {
  const url = text(value, 2048, true);
  if (!url.startsWith('https://') || /[\s\\\u0000-\u001f\u007f]/.test(url)) return invalid();
  try {
    const parsed = new URL(url);
    if (parsed.protocol !== 'https:' || !parsed.hostname || parsed.username || parsed.password) return invalid();
  } catch { return invalid(); }
  // Validate only: NEVER fetch client-controlled links or images from this service.
  return url;
}
const UPLOAD_FILE_MIME: Record<string, string> = {
  pdf: 'application/pdf',
  png: 'image/png',
  jpg: 'image/jpeg',
  jpeg: 'image/jpeg',
  webp: 'image/webp',
  docx: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  pptx: 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  xlsx: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  odt: 'application/vnd.oasis.opendocument.text',
  txt: 'text/plain',
  md: 'text/plain',
};
const FILE_MIME: Record<string, string> = {
  ...UPLOAD_FILE_MIME,
  doc: 'application/msword',
  ppt: 'application/vnd.ms-powerpoint',
};
const FILE_KIND: Record<string, 'link' | 'image'> = {
  'application/pdf': 'link',
  'image/png': 'image',
  'image/jpeg': 'image',
  'image/webp': 'image',
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document': 'link',
  'application/vnd.openxmlformats-officedocument.presentationml.presentation': 'link',
  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet': 'link',
  'application/vnd.oasis.opendocument.text': 'link',
  'text/plain': 'link',
  'application/msword': 'link',
  'application/vnd.ms-powerpoint': 'link',
};
const CATEGORIES = ['pdf', 'slide', 'exercise', 'handout', 'other'];
function fileName(value: unknown): string {
  const name = text(value, 180, true);
  if (/[\/\\\u0000-\u001f\u007f]/.test(name) || !/\.([^.]+)$/.test(name)) return invalid();
  return name;
}
function fileFields(value: RecordValue, roomId?: string): RecordValue {
  const name = fileName(value.file_name);
  if (typeof value.file_size_bytes === 'number' && value.file_size_bytes > 10485760) return fail(413, 'file_too_large');
  const size = integer(value.file_size_bytes, 1, 10485760);
  const mime = enumValue(value.mime_type, Object.values(FILE_MIME));
  const path = text(value.storage_path, 130, true);
  const match = /^([0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12})\/([0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12})\/original\.(pdf|png|jpg|jpeg|webp|docx|pptx|xlsx|odt|txt|md)$/.exec(path);
  if (!match || roomId && match[1] !== roomId.toLowerCase() || FILE_MIME[match[3]] !== mime ||
      FILE_MIME[name.split('.').pop()!.toLowerCase()] !== mime || match[2] !== value.upload_id && value.upload_id !== undefined) return invalid();
  return { file_name: name, file_size_bytes: size, mime_type: mime, storage_path: path };
}
function materialRequest(input: unknown, roomId: string): RecordValue {
  const value = exact(input, ['id', 'subject_id', 'title', 'description', 'kind', 'category', 'text', 'url', 'status', 'upload_id', 'file_name', 'file_size_bytes', 'mime_type', 'storage_path']);
  const kind = enumValue(value.kind, ['text', 'link', 'image']);
  const category = value.category == null ? null : enumValue(value.category, CATEGORIES);
  const isFile = value.storage_path != null || value.upload_id != null || value.file_name != null || value.file_size_bytes != null || value.mime_type != null;
  let content: string | null = null;
  let url: string | null = null;
  const fields: RecordValue = {};
  if (isFile) {
    const uploadId = uuid(value.upload_id);
    if (uploadId !== uploadId.toLowerCase() || value.url != null || value.text != null) return invalid();
    Object.assign(fields, fileFields(value, roomId), { upload_id: uploadId });
    if (kind !== FILE_KIND[value.mime_type as string]) return invalid();
  } else if (kind === 'text') {
    if (value.url != null) return invalid();
    content = text(value.text, 16000, true);
  } else {
    if (value.text != null) return invalid();
    url = httpsUrl(value.url);
  }
  return { ...identityField(value), subject_id: uuid(value.subject_id), title: text(value.title, 160, true),
    description: text(value.description === undefined ? '' : value.description, 8000), kind,
    ...(value.category === undefined ? {} : { category }), text: content, url,
    status: enumValue(value.status, ['draft', 'published', 'archived']), ...fields };
}
function materialRecord(input: unknown, roomId: string): void {
  if (!object(input)) return invalid();
  const row = input;
  const kind = enumValue(row.kind, ['text', 'link', 'image']);
  if (row.category != null) enumValue(row.category, CATEGORIES);
  if (row.storage_path != null) {
    if (row.storage_bucket === 'atividades') {
      const path = text(row.storage_path, 255, true);
      const parts = path.split('/');
      if (parts.length !== 3) return invalid();
      if (!UUID.test(parts[0]) || parts[0].toLowerCase() !== roomId.toLowerCase()) return invalid();
      if (!UUID.test(parts[1]) || (row.subject_id != null && parts[1].toLowerCase() !== (row.subject_id as string).toLowerCase())) return invalid();
      const name = fileName(row.file_name);
      if (parts[2] !== name) return invalid();
      const mime = enumValue(row.mime_type, Object.values(FILE_MIME));
      const ext = name.split('.').pop()!.toLowerCase();
      if (FILE_MIME[ext] !== mime || kind !== FILE_KIND[mime]) return invalid();
      if (row.file_size_bytes != null) integer(row.file_size_bytes, 1, 10485760);
      if (row.url != null) httpsUrl(row.url);
      if (row.text != null) return invalid();
    } else {
      fileFields(row, roomId);
      if (row.storage_bucket !== 'materiais' || row.text != null || kind !== FILE_KIND[row.mime_type as string]) return invalid();
      httpsUrl(row.url);
    }
  } else {
    if (row.file_name != null || row.file_size_bytes != null || row.mime_type != null || row.storage_bucket != null) return invalid();
    if (kind === 'text') text(row.text, 16000, true);
    else httpsUrl(row.url);
  }
  if (row.created_at !== undefined) instant(row.created_at);
  if (row.updated_at !== undefined) instant(row.updated_at);
  text(row.title, 160, true);
  text(row.description, 8000);
  enumValue(row.status, ['draft', 'published', 'archived']);
  uuid(row.subject_id);
}
function timeOfDay(value: unknown): string {
  if (typeof value !== 'string' || !/^(?:[01]\d|2[0-3]):[0-5]\d(?::[0-5]\d)?$/.test(value)) return invalid();
  return value;
}
function timeSeconds(value: string): number {
  const [hours, minutes, seconds = 0] = value.split(':').map(Number);
  return hours * 3600 + minutes * 60 + seconds;
}
function slot(input: unknown): RecordValue {
  const value = exact(input, ['id', 'subject_id', 'weekday', 'start_time', 'end_time', 'location', 'valid_from', 'valid_to', 'active']);
  const start = timeOfDay(value.start_time); const end = timeOfDay(value.end_time);
  if (timeSeconds(end) <= timeSeconds(start)) return invalid();
  const from = value.valid_from == null ? null : date(value.valid_from);
  const to = value.valid_to == null ? null : date(value.valid_to);
  if (from && to && to < from) return invalid();
  return { ...identityField(value), subject_id: uuid(value.subject_id), weekday: integer(value.weekday, 1, 7),
    start_time: start, end_time: end, location: text(value.location === undefined ? '' : value.location, 500),
    valid_from: from, valid_to: to, active: boolean(value.active) };
}
function subjectPayload(input: unknown): RecordValue {
  const value = exact(input, ['id', 'name', 'external_code', 'abbreviation', 'teacher_name', 'description', 'archived']);
  const result: RecordValue = { ...identityField(value), name: text(value.name, 120, true), archived: boolean(value.archived) };
  for (const [key, max] of [['external_code', 80], ['abbreviation', 40], ['teacher_name', 160], ['description', 8000]] as const) {
    if (key in value) result[key] = value[key] === null ? null : text(value[key], max);
  }
  return result;
}
function scheduleEnvelope(value: unknown, roomId: string): RecordValue {
  const result = unwrap(value);
  if (result.template_only !== true || !Array.isArray(result.slots) || !hasRoomCapability(result.capabilities, 'can_read')) return fail(502, 'unavailable');
  for (const row of result.slots) recordEnvelope({ slot: row }, 'slot', roomId);
  return result;
}
function mutation(data: RecordValue, updating: boolean) {
  if (!Object.hasOwn(data, 'expected_version')) return invalid();
  const version = updating ? integer(data.expected_version, 1, 2147483647) : data.expected_version === null ? null : invalid();
  const requestId = data.request_id;
  if (typeof requestId !== 'string' || !/^[A-Za-z0-9._:-]{8,128}$/.test(requestId)) return invalid();
  return { p_expected_version: version, p_request_id: requestId };
}
function recordEnvelope(value: unknown, key: string, roomId: string, id: string | null = null): RecordValue {
  const result = unwrap(value);
  const row = result[key];
  if (!object(row) || typeof row.id !== 'string' || !UUID.test(row.id) || typeof row.room_id !== 'string' || row.room_id.toLowerCase() !== roomId.toLowerCase() ||
      id !== null && row.id.toLowerCase() !== id.toLowerCase() || !Number.isSafeInteger(row.version) || (row.version as number) < 1) return fail(502, 'unavailable');
  const fields: Record<string, readonly string[]> = {
    event: ['subject_id', 'title', 'description', 'kind', 'all_day', 'start_date', 'end_date_exclusive', 'starts_at', 'ends_at', 'timezone', 'location', 'status'],
    notice: ['subject_id', 'title', 'body', 'pinned', 'status', 'publish_at', 'expires_at'],
    material: ['subject_id', 'title', 'description', 'kind', 'category', 'text', 'url', 'status', 'file_name', 'file_size_bytes', 'mime_type', 'storage_path', 'storage_bucket', 'created_at', 'updated_at'],
    slot: ['subject_id', 'weekday', 'start_time', 'end_time', 'location', 'valid_from', 'valid_to', 'active'],
    subject: ['name', 'external_code', 'abbreviation', 'teacher_name', 'description', 'archived'],
  };
  const payload: RecordValue = {};
  for (const field of fields[key]) if (Object.hasOwn(row, field)) payload[field] = row[field];
  // SQL records include both nullable temporal column pairs; request payloads may not mix them.
  if (key === 'event') {
    const inactive = row.all_day === true ? ['starts_at', 'ends_at'] : ['start_date', 'end_date_exclusive'];
    for (const field of inactive) if (payload[field] === null) delete payload[field];
  }
  const validators: Record<string, (input: unknown) => RecordValue> = { event, notice, slot, subject: subjectPayload };
  try { if (key === 'material') materialRecord(payload, roomId); else validators[key](payload); } catch { return fail(502, 'unavailable'); }
  return { [key]: row };
}
const ROLES = ['leader', 'vice', 'committee', 'teacher'];
function accountId(value: unknown): string {
  if (typeof value !== 'string' || !ACCOUNT_ID.test(value)) return invalid();
  return value;
}
function grantSubject(role: string, value: unknown): string | null {
  if (role === 'teacher') return uuid(value);
  if (value != null) return invalid();
  return null;
}
function roleRow(value: unknown, key: string, roomId: string): RecordValue {
  if (!object(value) || value.room_id !== roomId || typeof value.account_id !== 'string' || !ACCOUNT_ID.test(value.account_id) || typeof value.enabled !== 'boolean') return fail(502, 'unavailable');
  if (key === 'grant' && (typeof value.role !== 'string' || !ROLES.includes(value.role) ||
      value.role === 'teacher' && (typeof value.subject_id !== 'string' || !UUID.test(value.subject_id)) ||
      value.role !== 'teacher' && value.subject_id !== null)) return fail(502, 'unavailable');
  return value;
}
function grantsEnvelope(value: unknown, roomId: string): RecordValue {
  const result = unwrap(value);
  if (!Array.isArray(result.grants) || !Array.isArray(result.educators)) return fail(502, 'unavailable');
  for (const row of result.grants) roleRow(row, 'grant', roomId);
  for (const row of result.educators) roleRow(row, 'educator', roomId);
  return { grants: result.grants, educators: result.educators };
}
async function confirmRole(rpc: Rpc, base: RecordValue, op: Operation, raw: unknown, roomId: string): Promise<RecordValue> {
  const ack = unwrap(raw);
  const row = roleRow(ack[op.key], op.key, roomId);
  const args = op.args;
  if (row.account_id !== args.p_account_id || row.enabled !== args.p_enabled ||
      op.key === 'grant' && (row.role !== args.p_role || row.subject_id !== args.p_subject_id)) return fail(502, 'unavailable');
  try {
    const read = grantsEnvelope(await rpc('academic_list_role_grants', base), roomId);
    const rows = read[op.key === 'grant' ? 'grants' : 'educators'] as RecordValue[];
    const match = rows.find((item) => item.account_id === row.account_id &&
      (op.key !== 'grant' || item.role === row.role && item.subject_id === row.subject_id));
    if (row.enabled === true && match?.enabled !== true || row.enabled === false && match?.enabled === true) return fail(502, 'readback_failed');
    return { [op.key]: match ?? row };
  } catch { return fail(502, 'readback_failed'); }
}
type Operation = { name: string; args: RecordValue; subjectId: string | null; capability: RoomCapability;
  key: string; list?: boolean; mutation?: boolean; classAdmin?: boolean; recordId?: string; readback?: { name: string; idParam: string };
  publishNotice?: boolean };
function operation(data: RecordValue): Operation {
  const common = ['action', 'room_id', 'subject_id'];
  if (data.action === 'list_events') {
    exact(data, [...common, 'view', 'anchor_date', 'start_date', 'end_date', 'limit', 'cursor', 'include_cancelled']);
    const subjectId = subject(data.subject_id);
    return { name: 'academic_list_events', args: { p_subject_id: subjectId, ...calendarWindow(data), ...pagination(data, 'include_cancelled') },
      subjectId, capability: 'can_read', key: 'events', list: true };
  }
  if (data.action === 'get_event') {
    exact(data, [...common, 'event_id']);
    const id = uuid(data.event_id);
    return { name: 'academic_get_event', args: { p_event_id: id }, subjectId: subject(data.subject_id), capability: 'can_read', key: 'event', recordId: id };
  }
  if (data.action === 'upsert_event') {
    exact(data, ['action', 'room_id', 'event', 'expected_version', 'request_id', 'publish_notice']);
    const payload = event(data.event);
    const publishNotice = 'publish_notice' in data ? boolean(data.publish_notice) : undefined;
    const args: RecordValue = { p_event: payload, ...mutation(data, 'id' in payload) };
    if (publishNotice !== undefined) args.p_publish_notice = publishNotice;
    return { name: 'academic_upsert_event', args, subjectId: payload.subject_id as string | null,
      capability: 'can_publish_events', publishNotice, key: 'event', mutation: true, recordId: payload.id as string | undefined,
      readback: { name: 'academic_get_event', idParam: 'p_event_id' } };
  }
  if (data.action === 'cancel_event') {
    exact(data, [...common, 'event_id', 'expected_version', 'request_id']);
    const id = uuid(data.event_id);
    return { name: 'academic_cancel_event', args: { p_event_id: id, ...mutation(data, true) }, subjectId: subject(data.subject_id),
      capability: 'can_publish_events', key: 'event', mutation: true, recordId: id, readback: { name: 'academic_get_event', idParam: 'p_event_id' } };
  }
  if (data.action === 'list_notices') {
    exact(data, [...common, 'limit', 'cursor', 'include_archived']);
    const subjectId = subject(data.subject_id);
    return { name: 'academic_list_notices', args: { p_subject_id: subjectId, ...pagination(data, 'include_archived') },
      subjectId, capability: 'can_read', key: 'notices', list: true };
  }
  if (data.action === 'get_notice') {
    exact(data, [...common, 'notice_id']);
    const id = uuid(data.notice_id);
    return { name: 'academic_get_notice', args: { p_notice_id: id }, subjectId: subject(data.subject_id), capability: 'can_read', key: 'notice', recordId: id };
  }
  if (data.action === 'upsert_notice') {
    exact(data, ['action', 'room_id', 'notice', 'expected_version', 'request_id']);
    const payload = notice(data.notice);
    return { name: 'academic_upsert_notice', args: { p_notice: payload, ...mutation(data, 'id' in payload) }, subjectId: payload.subject_id as string | null,
      capability: 'can_publish_notices', key: 'notice', mutation: true, recordId: payload.id as string | undefined,
      readback: { name: 'academic_get_notice', idParam: 'p_notice_id' } };
  }
  if (data.action === 'archive_notice') {
    exact(data, [...common, 'notice_id', 'expected_version', 'request_id']);
    const id = uuid(data.notice_id);
    return { name: 'academic_archive_notice', args: { p_notice_id: id, ...mutation(data, true) }, subjectId: subject(data.subject_id),
      capability: 'can_publish_notices', key: 'notice', mutation: true, recordId: id, readback: { name: 'academic_get_notice', idParam: 'p_notice_id' } };
  }
  if (data.action === 'list_materials') {
    exact(data, [...common, 'query', 'limit', 'cursor', 'include_archived']);
    const subjectId = subject(data.subject_id);
    return { name: 'academic_list_materials', args: { p_subject_id: subjectId,
      p_query: text(data.query === undefined ? '' : data.query, 200), ...pagination(data, 'include_archived') },
      subjectId, capability: 'can_read', key: 'materials', list: true };
  }
  if (data.action === 'get_material') {
    exact(data, [...common, 'material_id']);
    const id = uuid(data.material_id);
    return { name: 'academic_get_material', args: { p_material_id: id }, subjectId: subject(data.subject_id), capability: 'can_read', key: 'material', recordId: id };
  }
  if (data.action === 'upsert_material') {
    exact(data, ['action', 'room_id', 'material', 'expected_version', 'request_id']);
    const payload = materialRequest(data.material, uuid(data.room_id));
    return { name: 'academic_upsert_material', args: { p_material: payload, ...mutation(data, 'id' in payload) }, subjectId: payload.subject_id as string,
      capability: 'can_upload_documents', key: 'material', mutation: true, recordId: payload.id as string | undefined,
      readback: { name: 'academic_get_material', idParam: 'p_material_id' } };
  }
  if (data.action === 'archive_material') {
    exact(data, [...common, 'material_id', 'expected_version', 'request_id']);
    const id = uuid(data.material_id);
    return { name: 'academic_archive_material', args: { p_material_id: id, ...mutation(data, true) }, subjectId: subject(data.subject_id),
      capability: 'can_upload_documents', key: 'material', mutation: true, recordId: id, readback: { name: 'academic_get_material', idParam: 'p_material_id' } };
  }
  if (data.action === 'list_schedule') {
    exact(data, common);
    const subjectId = subject(data.subject_id);
    return { name: 'academic_list_schedule', args: { p_subject_id: subjectId }, subjectId, capability: 'can_read', key: 'slots' };
  }
  if (data.action === 'upsert_schedule') {
    exact(data, ['action', 'room_id', 'slot', 'expected_version', 'request_id']);
    const payload = slot(data.slot);
    return { name: 'academic_upsert_schedule', args: { p_slot: payload, ...mutation(data, 'id' in payload) },
      subjectId: payload.subject_id as string, capability: 'can_admin', key: 'slot', mutation: true, recordId: payload.id as string | undefined };
  }
  if (data.action === 'upsert_subject') {
    exact(data, ['action', 'room_id', 'subject', 'expected_version', 'request_id']);
    const payload = subjectPayload(data.subject);
    return { name: 'academic_upsert_subject', args: { p_subject: payload, ...mutation(data, 'id' in payload) },
      subjectId: null, capability: 'can_admin', key: 'subject', mutation: true, recordId: payload.id as string | undefined };
  }
  if (data.action === 'list_role_grants') {
    exact(data, ['action', 'room_id']);
    return { name: 'academic_list_role_grants', args: {}, subjectId: null, capability: 'can_admin', key: 'grants', classAdmin: true };
  }
  if (data.action === 'set_role_grant') {
    exact(data, [...common, 'account_id', 'role', 'enabled']);
    const role = enumValue(data.role, ROLES);
    const subjectId = grantSubject(role, data.subject_id);
    return { name: 'academic_set_role_grant', args: { p_account_id: accountId(data.account_id), p_role: role,
      p_subject_id: subjectId, p_enabled: boolean(data.enabled) }, subjectId, capability: 'can_admin', key: 'grant', classAdmin: true, mutation: true };
  }
  if (data.action === 'set_educator') {
    exact(data, ['action', 'room_id', 'account_id', 'enabled']);
    return { name: 'academic_set_educator', args: { p_account_id: accountId(data.account_id), p_enabled: boolean(data.enabled) },
      subjectId: null, capability: 'can_admin', key: 'educator', classAdmin: true, mutation: true };
  }
  if (data.action === 'attendance_summary' || data.action === 'attendance_report') {
    exact(data, [...common, 'from', 'to', 'start_date', 'end_date', 'account_id']);
    const subjectId = subject(data.subject_id);
    const fromRaw = data.from ?? data.start_date;
    const toRaw = data.to ?? data.end_date;
    const fromDate = fromRaw == null ? null : date(fromRaw);
    const toDate = toRaw == null ? null : date(toRaw);
    const targetAccount = data.account_id ? text(data.account_id, 40) : null;
    return {
      name: data.action,
      args: {
        p_subject_id: subjectId,
        p_from: fromDate,
        p_to: toDate,
        p_account_id: targetAccount,
      },
      subjectId,
      capability: 'can_read',
      key: data.action,
    };
  }
  if (data.action === 'get_attendance') {
    exact(data, [...common, 'date']);
    const subjectId = subject(data.subject_id);
    const sessionDate = date(data.date);
    return {
      name: 'get_room_attendance',
      args: {
        p_date: sessionDate,
        p_subject_id: subjectId,
      },
      subjectId,
      capability: 'can_read',
      key: 'attendance',
    };
  }
  if (data.action === 'save_attendance') {
    exact(data, [...common, 'date', 'records', 'slots_count', 'summary']);
    const subjectId = subject(data.subject_id);
    const sessionDate = date(data.date);
    if (!Array.isArray(data.records)) return invalid();
    for (const record of data.records) {
      if (!object(record)) return invalid();
      if ('attended_slots' in record && record.attended_slots !== undefined) {
        integer(record.attended_slots, 0, 6);
      }
    }
    const slotsCount = data.slots_count === undefined ? null : integer(data.slots_count, 1, 6);
    let summary: string | null = null;
    if (data.summary !== undefined && data.summary !== null) {
      if (typeof data.summary !== 'string') return invalid();
      const trimmed = data.summary.trim();
      if (trimmed.length > 300 || trimmed.includes('\u0000')) return invalid();
      summary = trimmed.length > 0 ? trimmed : null;
    }
    return {
      name: 'save_attendance',
      args: {
        p_subject_id: subjectId,
        p_date: sessionDate,
        p_records: data.records,
        p_slots_count: slotsCount,
        p_summary: summary,
      },
      subjectId,
      capability: 'can_read',
      key: 'save_attendance',
      mutation: true,
    };
  }
  return invalid();
}
async function readBody(request: Request): Promise<unknown> {
  if (Number(request.headers.get('content-length') ?? '0') > MAX_BODY) return fail(413, 'request_too_large');
  const reader = request.body?.getReader();
  if (!reader) return invalid();
  const chunks: Uint8Array[] = [];
  let length = 0;
  try {
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      length += value.byteLength;
      if (length > MAX_BODY) { await reader.cancel(); return fail(413, 'request_too_large'); }
      chunks.push(value);
    }
    const bytes = new Uint8Array(length);
    let offset = 0;
    for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.byteLength; }
    return JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(bytes));
  } catch (error) {
    if (error instanceof Failure) throw error;
    return invalid();
  } finally { reader.releaseLock(); }
}
function unwrap(value: unknown): RecordValue {
  if (value == null) return fail(403, 'denied');
  if (!object(value)) return fail(502, 'unavailable');
  if ('error_code' in value) {
    const statuses: Record<string, number> = { version_conflict: 409, idempotency_conflict: 409, invalid_arguments: 400, not_found: 404, denied: 403,
      upload_missing: 404, upload_expired: 410, file_metadata_mismatch: 409, file_edit_requires_upload: 409,
      file_too_large: 413, unsupported_media_type: 415, rate_limited: 429, storage_unavailable: 502 };
    const code = value.error_code;
    if (typeof code !== 'string' || !Object.hasOwn(statuses, code)) return fail(502, 'unavailable');
    return fail(statuses[code], code);
  }
  return value;
}

function signature(bytes: Uint8Array, mime?: string): string | null {
  const ascii = (start: number, count: number) => String.fromCharCode(...bytes.subarray(start, start + count));
  if (ascii(0, 5) === '%PDF-') return 'application/pdf';
  if ([137, 80, 78, 71, 13, 10, 26, 10].every((byte, index) => bytes[index] === byte)) return 'image/png';
  if (bytes[0] === 255 && bytes[1] === 216 && bytes[2] === 255) return 'image/jpeg';
  if (ascii(0, 4) === 'RIFF' && ascii(8, 4) === 'WEBP') return 'image/webp';
  if (bytes.length >= 4 && bytes[0] === 0x50 && bytes[1] === 0x4B && bytes[2] === 0x03 && bytes[3] === 0x04) {
    if (mime && [
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'application/vnd.oasis.opendocument.text',
    ].includes(mime)) return mime;
  }
  if (mime === 'text/plain' && !bytes.subarray(0, Math.min(bytes.length, 4096)).includes(0)) return 'text/plain';
  return null;
}
export function createHandler({ rpc, storage }: Dependencies) {
  return async (request: Request): Promise<Response> => {
    if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers });
    if (request.method !== 'POST') return json(405, { error_code: 'method_not_allowed' });
    const token = /^Bearer ([A-Za-z0-9._~-]{16,512})$/.exec(request.headers.get('authorization') ?? '')?.[1];
    if (!token) return json(401, { error_code: 'invalid_session' });
    try {
      const body = await readBody(request);
      if (!object(body)) return invalid();
      const account = await rpc('verify_session', { p_session_token: token });
      if (!object(account) || typeof account.id !== 'string' || !ACCOUNT_ID.test(account.id) || typeof account.role !== 'string' || !account.role || 'session_token' in account) return fail(401, 'invalid_session');
      if (body.action === 'prepare_material_upload') {
        exact(body, ['action', 'room_id', 'subject_id', 'request_id', 'file_name', 'file_size_bytes', 'mime_type']);
        const roomId = uuid(body.room_id); const subjectId = uuid(body.subject_id);
        const name = fileName(body.file_name);
        const mime = enumValue(body.mime_type, Object.values(UPLOAD_FILE_MIME));
        if (UPLOAD_FILE_MIME[name.split('.').pop()!.toLowerCase()] !== mime) return fail(415, 'unsupported_media_type');
        if (typeof body.file_size_bytes === 'number' && body.file_size_bytes > 10485760) return fail(413, 'file_too_large');
        const size = integer(body.file_size_bytes, 1, 10485760);
        const requestId = mutation({ expected_version: null, request_id: body.request_id }, false).p_request_id;
        const caps = parseRoomCapabilities(await rpc('room_capabilities', { p_session_token: token, p_room_id: roomId, p_subject_id: subjectId }));
        if (!hasRoomCapability(caps, 'can_upload_documents', subjectId)) return fail(403, 'denied');
        if (!storage) return fail(502, 'storage_unavailable');
        const result = unwrap(await rpc('academic_prepare_material_upload', {
          p_session_token: token, p_room_id: roomId, p_subject_id: subjectId, p_request_id: requestId,
          p_file: { file_name: name, file_size_bytes: size, mime_type: mime },
        }));
        const uploadId = uuid(result.upload_id);
        fileFields({ ...result, upload_id: uploadId, file_name: name, file_size_bytes: size, mime_type: mime }, roomId);
        if (result.bucket !== 'materiais') return fail(502, 'unavailable');
        const signed = await storage.createSignedUploadUrl(result.storage_path as string);
        if (!signed.token) return fail(502, 'storage_unavailable');
        return json(200, { upload_id: uploadId, bucket: 'materiais', storage_path: result.storage_path,
          expires_at: result.expires_at, token: signed.token });
      }
      if (body.action === 'abort_material_upload') {
        exact(body, ['action', 'room_id', 'upload_id']);
        const roomId = uuid(body.room_id);
        const result = unwrap(await rpc('academic_abort_material_upload', {
          p_session_token: token, p_room_id: roomId, p_upload_id: uuid(body.upload_id),
        }));
        if (result.state !== 'aborted' && result.state !== 'committed') return fail(502, 'unavailable');
        return json(200, result);
      }
      if (body.action === 'material_file_url') {
        exact(body, ['action', 'room_id', 'material_id']);
        const roomId = uuid(body.room_id); const materialId = uuid(body.material_id);
        const result = recordEnvelope(await rpc('academic_get_material', {
          p_session_token: token, p_room_id: roomId, p_material_id: materialId,
        }), 'material', roomId, materialId);
        const row = result.material as RecordValue;
        const caps = parseRoomCapabilities(await rpc('room_capabilities', {
          p_session_token: token, p_room_id: roomId, p_subject_id: row.subject_id,
        }));
        if (!hasRoomCapability(caps, 'can_read', row.subject_id as string)) return fail(403, 'denied');
        if (row.storage_path == null || row.status !== 'published') return fail(404, 'not_found');
        if (!storage) return fail(502, 'storage_unavailable');
        const bucket = (row.storage_bucket as string) || 'materiais';
        const signed = await storage.createSignedUrl(row.storage_path as string, 300, bucket);
        return json(200, { url: signed.signedUrl, expires_at: new Date(Date.now() + 300000).toISOString(),
          mime_type: row.mime_type, file_size_bytes: row.file_size_bytes, version: row.version });
      }
      const op = operation(body);
      const roomId = uuid(body.room_id);
      const base = { p_session_token: token, p_room_id: roomId };
      const caps = parseRoomCapabilities(await rpc('room_capabilities', { ...base, p_subject_id: op.subjectId }));
      if (!hasRoomCapability(caps, op.capability, op.subjectId) || op.classAdmin && !isClassAdmin(caps)) return fail(403, 'denied');
      if (op.publishNotice === true && !hasRoomCapability(caps, 'can_publish_notices', op.subjectId)) return fail(403, 'denied');
      if (op.name === 'academic_upsert_material') {
        const payload = op.args.p_material as RecordValue;
        if (payload.upload_id != null) {
          if (!storage) return fail(502, 'storage_unavailable');
          const inspected = unwrap(await rpc('academic_inspect_material_upload', {
            ...base, p_upload_id: payload.upload_id, p_subject_id: payload.subject_id,
            p_request_id: op.args.p_request_id, p_material: payload, p_expected_version: op.args.p_expected_version,
          }));
          if (inspected.replay !== true) {
            const path = payload.storage_path as string;
            if (inspected.storage_path !== path || inspected.mime_type !== payload.mime_type || inspected.file_size_bytes !== payload.file_size_bytes)
              return fail(409, 'file_metadata_mismatch');
            let downloaded: Awaited<ReturnType<StorageApi['download']>>;
            try { downloaded = await storage.download(path); } catch { return fail(404, 'upload_missing'); }
            if (downloaded.size !== payload.file_size_bytes || downloaded.bytes.byteLength !== payload.file_size_bytes)
              return fail(409, 'file_metadata_mismatch');
            if (downloaded.contentType !== payload.mime_type || signature(downloaded.bytes, payload.mime_type as string) !== payload.mime_type)
              return fail(415, 'file_type_mismatch');
          }
        }
      }
      const raw = await rpc(op.name, { ...base, ...op.args });
      if (op.name === 'academic_list_role_grants') return json(200, grantsEnvelope(raw, roomId));
      if (op.classAdmin) return json(200, await confirmRole(rpc, base, op, raw, roomId));
      if (op.list) return json(200, listEnvelope(raw, op.key, roomId, op.args.p_limit as number));
      if (op.name === 'academic_list_schedule') return json(200, scheduleEnvelope(raw, roomId));
      if (op.name === 'attendance_summary' || op.name === 'attendance_report' || op.name === 'get_room_attendance' || op.name === 'save_attendance') {
        return json(200, unwrap(raw));
      }
      const result = recordEnvelope(raw, op.key, roomId, op.recordId ?? null);
      if (op.readback) {
        const saved = result[op.key] as RecordValue;
        try {
          const read = await rpc(op.readback.name, { ...base, [op.readback.idParam]: saved.id });
          const persisted = recordEnvelope(read, op.key, roomId, saved.id as string);
          const actual = persisted[op.key] as RecordValue;
          const requiredState = op.name === 'academic_cancel_event' ? 'cancelled' : op.name === 'academic_archive_notice' || op.name === 'academic_archive_material' ? 'archived' : null;
          if ((actual.version as number) < (saved.version as number) || requiredState !== null && actual.status !== requiredState) return fail(502, 'readback_failed');
          return json(200, persisted);
        } catch { return fail(502, 'readback_failed'); }
      }
      return json(200, result);
    } catch (error) {
      if (error instanceof Failure) return json(error.status, { error_code: error.code });
      // SQL bodies, identities and bearer credentials must not escape to logs/responses.
      return json(502, { error_code: 'unavailable' });
    }
  };
}

const RPC_ALLOWLIST = new Set([
  'verify_session', 'room_capabilities',
  'academic_list_events', 'academic_get_event', 'academic_upsert_event', 'academic_cancel_event',
  'academic_list_schedule', 'academic_upsert_schedule', 'academic_upsert_subject',
  'academic_list_notices', 'academic_get_notice', 'academic_upsert_notice', 'academic_archive_notice',
  'academic_list_materials', 'academic_get_material', 'academic_upsert_material', 'academic_archive_material',
  'academic_prepare_material_upload', 'academic_abort_material_upload', 'academic_inspect_material_upload',
  'academic_list_role_grants', 'academic_set_role_grant', 'academic_set_educator',
  'attendance_summary', 'attendance_report', 'get_room_attendance', 'save_attendance',
]);

export function createPostgrestRpc(config: { url: string; key: string; fetch?: typeof fetch }): Rpc {
  if (!/^https:\/\/[a-z0-9][a-z0-9-]*\.supabase\.co\/?$/.test(config.url) || !config.key || /[\r\n]/.test(config.key)) throw new Error('Server configuration missing');
  const url = config.url.replace(/\/$/, '');
  const fetcher = config.fetch ?? globalThis.fetch;
  return async (name, args) => {
    if (!RPC_ALLOWLIST.has(name)) throw new Error('RPC not allowed');
    try {
      const response = await fetcher(`${url}/rest/v1/rpc/${name}`, {
        method: 'POST', redirect: 'error',
        headers: { apikey: config.key, Authorization: `Bearer ${config.key}`, 'Content-Type': 'application/json' },
        body: JSON.stringify(args), signal: AbortSignal.timeout(10000),
      });
      if (!response.ok) throw new Error('RPC failed');
      return await response.json();
    } catch { throw new Error('RPC failed'); }
  };
}

export function createStorageApi(config: { url: string; key: string; fetch?: typeof fetch }): StorageApi {
  if (!/^https:\/\/[a-z0-9][a-z0-9-]*\.supabase\.co\/?$/.test(config.url) || !config.key || /[\r\n]/.test(config.key)) throw new Error('Server configuration missing');
  const base = `${config.url.replace(/\/$/, '')}/storage/v1`;
  const fetcher = config.fetch ?? globalThis.fetch;
  const auth = { apikey: config.key, Authorization: `Bearer ${config.key}` };
  const endpoint = (path: string, b = 'materiais') => `${encodeURIComponent(b)}/${path.split('/').map(encodeURIComponent).join('/')}`;
  const request = async (url: string, init: RequestInit) => {
    const response = await fetcher(url, { ...init, redirect: 'error', signal: AbortSignal.timeout(20000) });
    if (!response.ok) throw new Error('Storage failed');
    return response;
  };
  return {
    async createSignedUploadUrl(path) {
      const result = await request(`${base}/object/upload/sign/${endpoint(path, 'materiais')}`, {
        method: 'POST', headers: { ...auth, 'Content-Type': 'application/json', 'x-upsert': 'false' }, body: '{}',
      });
      const body = await result.json();
      if (!object(body) || typeof body.token !== 'string' || !body.token) throw new Error('Storage failed');
      return { token: body.token, path };
    },
    async createSignedUrl(path, expiresIn, bucket = 'materiais') {
      const b = bucket === 'atividades' ? 'atividades' : 'materiais';
      const result = await request(`${base}/object/sign/${endpoint(path, b)}`, {
        method: 'POST', headers: { ...auth, 'Content-Type': 'application/json' }, body: JSON.stringify({ expiresIn }),
      });
      const body = await result.json();
      if (!object(body) || typeof body.signedURL !== 'string' ||
          !/^(?:\/storage\/v1)?\/object\/sign\/(?:materiais|atividades)\//.test(body.signedURL)) throw new Error('Storage failed');
      const signedPath = body.signedURL.startsWith('/storage/v1/') ? body.signedURL : `/storage/v1${body.signedURL}`;
      return { signedUrl: new URL(signedPath, config.url).toString() };
    },
    async download(path) {
      const result = await request(`${base}/object/${endpoint(path, 'materiais')}`, { method: 'GET', headers: auth });
      const length = Number(result.headers.get('content-length'));
      if (Number.isFinite(length) && length > 10485760) throw new Error('Storage failed');
      const bytes = new Uint8Array(await result.arrayBuffer());
      if (bytes.byteLength > 10485760) throw new Error('Storage failed');
      return { bytes, size: bytes.byteLength, contentType: result.headers.get('content-type') };
    },
  };
}

declare const Deno: { env: { get(name: string): string | undefined }; serve(handler: (request: Request) => Promise<Response>): unknown };
// Node imports do not initialize a server; the actual Supabase runtime wires only this production adapter.
if (typeof Deno !== 'undefined') {
  const url = Deno.env.get('SUPABASE_URL') ?? '';
  const key = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
  const rpc = createPostgrestRpc({ url, key });
  const storage = createStorageApi({ url, key });
  Deno.serve(createHandler({ rpc, storage }));
}
