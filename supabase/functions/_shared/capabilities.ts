/** Contract returned by public.room_capabilities; never derive grants from account.role. */
export type RoomCapabilities = Readonly<{
  can_read: boolean;
  can_admin: boolean;
  can_publish_events: boolean;
  can_publish_notices: boolean;
  can_upload_documents: boolean;
  room_role: string;
  allowed_subject_ids: readonly string[];
}>;

export function parseRoomCapabilities(value: unknown): RoomCapabilities | null {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return null;
  const input = value as Record<string, unknown>;
  const flags = ['can_read', 'can_admin', 'can_publish_events', 'can_publish_notices', 'can_upload_documents'] as const;
  const keys: readonly string[] = [...flags, 'room_role', 'allowed_subject_ids'];
  if (Object.keys(input).length !== keys.length || Object.keys(input).some((key) => !keys.includes(key))) return null;
  if (flags.some((key) => typeof input[key] !== 'boolean')) return null;
  if (typeof input.room_role !== 'string' || !input.room_role || input.room_role.trim() !== input.room_role || input.room_role.length > 64) return null;
  if (!Array.isArray(input.allowed_subject_ids) || input.allowed_subject_ids.some((id) =>
    typeof id !== 'string' || !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(id))) return null;
  const ids = input.allowed_subject_ids as string[];
  if (new Set(ids.map((id) => id.toLowerCase())).size !== ids.length) return null;
  return Object.freeze({
    can_read: input.can_read as boolean, can_admin: input.can_admin as boolean,
    can_publish_events: input.can_publish_events as boolean,
    can_publish_notices: input.can_publish_notices as boolean,
    can_upload_documents: input.can_upload_documents as boolean,
    room_role: input.room_role, allowed_subject_ids: Object.freeze([...ids]),
  });
}

export type RoomCapability = 'can_read' | 'can_admin' | 'can_publish_events' | 'can_publish_notices' | 'can_upload_documents';

/** Only use with freshly fetched room_capabilities for the same room/subject. SQL revalidates every operation. */
export function hasRoomCapability(value: unknown, capability: RoomCapability, subjectId: string | null = null): boolean {
  const caps = parseRoomCapabilities(value);
  if (subjectId !== null && (typeof subjectId !== 'string' || !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(subjectId))) return false;
  if (!caps?.can_read || !['can_read', 'can_admin', 'can_publish_events', 'can_publish_notices', 'can_upload_documents'].includes(capability)) return false;
  if (!caps[capability]) return false;
  if (caps.room_role === 'teacher' && capability !== 'can_read' && capability !== 'can_admin') {
    return typeof subjectId === 'string' && caps.allowed_subject_ids.some((id) => id.toLowerCase() === subjectId.toLowerCase());
  }
  return true;
}

/** Role/educator changes require an actual classroom admin, never a global admin or developer shortcut. */
export function isClassAdmin(value: unknown): boolean {
  const caps = parseRoomCapabilities(value);
  return caps?.room_role === 'admin' && hasRoomCapability(caps, 'can_admin');
}
