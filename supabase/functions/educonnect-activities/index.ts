// Deploy with verify_jwt = false. This endpoint uses opaque DB sessions, not Supabase Auth JWTs.
export type Rpc = (name: string, args: Record<string, unknown>) => Promise<unknown>;

export type Dependencies = {
  rpc: Rpc;
};

const headers = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info',
  'Access-Control-Max-Age': '86400',
  'Cache-Control': 'no-store',
  'Content-Type': 'application/json; charset=utf-8',
};

const json = (status: number, value: unknown) =>
  new Response(JSON.stringify(value), { status, headers });

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const MAX_BODY_BYTES = 16384;

const object = (value: unknown): value is Record<string, unknown> =>
  !!value && typeof value === 'object' && !Array.isArray(value);

async function readBoundedBody(
  request: Request,
  maxBytes = MAX_BODY_BYTES
): Promise<{ ok: true; body: string } | { ok: false; status: 413 | 400; error: string }> {
  const cl = request.headers.get('content-length');
  if (cl && Number(cl) > maxBytes) {
    return { ok: false, status: 413, error: 'Request too large' };
  }

  if (!request.body) {
    return { ok: true, body: '' };
  }

  const reader = request.body.getReader();
  const chunks: Uint8Array[] = [];
  let totalBytes = 0;

  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      if (value) {
        totalBytes += value.byteLength;
        if (totalBytes > maxBytes) {
          await reader.cancel();
          return { ok: false, status: 413, error: 'Request too large' };
        }
        chunks.push(value);
      }
    }
  } catch {
    return { ok: false, status: 400, error: 'Failed to read request body' };
  }

  const merged = new Uint8Array(totalBytes);
  let offset = 0;
  for (const chunk of chunks) {
    merged.set(chunk, offset);
    offset += chunk.byteLength;
  }

  return { ok: true, body: new TextDecoder().decode(merged) };
}

export function createHandler({ rpc }: Dependencies) {
  return async (request: Request): Promise<Response> => {
    if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers });
    if (request.method !== 'POST') return json(405, { error: 'Method not allowed' });

    // Authorization: Bearer 64hex
    const authHeader = request.headers.get('authorization') ?? '';
    const match = /^Bearer\s+([0-9a-f]{64})$/i.exec(authHeader.trim());
    if (!match) {
      return json(401, { error: 'unauthorized' });
    }
    const token = match[1].toLowerCase();

    const readRes = await readBoundedBody(request, MAX_BODY_BYTES);
    if (!readRes.ok) {
      return json(readRes.status, { error: readRes.error });
    }

    let data: unknown;
    try {
      data = JSON.parse(readRes.body || '{}');
    } catch {
      return json(400, { error: 'Invalid JSON' });
    }

    if (!object(data)) {
      return json(400, { error: 'Invalid request' });
    }

    // Strict parameter check: only action, room_id, limit permitted
    const allowedKeys = ['action', 'room_id', 'limit'];
    for (const key of Object.keys(data)) {
      if (!allowedKeys.includes(key)) {
        return json(400, { error: `Unexpected parameter: ${key}` });
      }
    }

    if (data.action !== 'list_activities') {
      return json(400, { error: 'Invalid action' });
    }

    if (typeof data.room_id !== 'string' || !UUID_RE.test(data.room_id.trim())) {
      return json(400, { error: 'Invalid room_id' });
    }
    const roomId = data.room_id.trim().toLowerCase();

    let limit = 8;
    if (data.limit !== undefined) {
      if (typeof data.limit !== 'number' || !Number.isSafeInteger(data.limit) || data.limit < 1 || data.limit > 8) {
        return json(400, { error: 'Invalid limit: must be integer between 1 and 8' });
      }
      limit = data.limit;
    }

    try {
      // 1. Verify session is active & valid
      const sessionAccount = await rpc('verify_session', { p_session_token: token });
      if (!sessionAccount || !object(sessionAccount) || !('id' in sessionAccount)) {
        return json(401, { error: 'invalid_session' });
      }

      // 2. Execute list activities RPC
      const result = (await rpc('academic_list_activities', {
        p_session_token: token,
        p_room_id: roomId,
        p_limit: limit,
      })) as Record<string, unknown> | null;

      if (!result || typeof result !== 'object') {
        return json(403, { error: 'denied' });
      }

      if (!object(result) || !Array.isArray(result.atividades)) {
        return json(500, { error: 'Invalid upstream response' });
      }
      const rows = result.atividades;

      // Whitelist sanitization: id, subject_id, disciplina, titulo, data, caminho, created_at
      // Excludes hash and any file secrets
      const sanitized = rows.map((row: any) => ({
        id: row.id,
        subject_id: row.subject_id,
        disciplina: row.disciplina,
        titulo: row.titulo,
        data: row.data,
        caminho: row.caminho,
        created_at: row.created_at,
      }));

      return json(200, { atividades: sanitized });
    } catch {
      return json(500, { error: 'Internal server error' });
    }
  };
}

declare const Deno: {
  env: { get(name: string): string | undefined };
  serve(handler: (request: Request) => Promise<Response>): unknown;
};

if (typeof Deno !== 'undefined' && 'serve' in Deno) {
  const url = Deno.env.get('SUPABASE_URL') ?? '';
  const key = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
  const rpc: Rpc = async (name, args) => {
    const response = await fetch(`${url}/rest/v1/rpc/${name}`, {
      method: 'POST',
      headers: {
        apikey: key,
        Authorization: `Bearer ${key}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify(args),
    });
    if (!response.ok) throw new Error('RPC failed');
    return response.json();
  };

  Deno.serve(createHandler({ rpc }));
}
