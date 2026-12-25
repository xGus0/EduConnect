import { parseRoomCapabilities, hasRoomCapability, isClassAdmin } from '../_shared/capabilities.ts';
import type { RoomCapabilities } from '../_shared/capabilities.ts';
import {
  MAX_DOCUMENT_BYTES,
  ALLOWED_MIME_TYPES,
  QUARANTINE_BUCKET,
  DOCUMENTS_BUCKET,
  UUID_REGEX,
  SHA256_REGEX,
  REQUEST_ID_REGEX,
  UPLOAD_TOKEN_REGEX,
  validateTitle,
  validateDescription,
  validateFileName,
  validateMimeType,
  validateSizeBytes,
  validateSha256,
  validateRequestId,
  validateUuid,
  validateUploadToken,
  validateExpectedVersion,
  PolicyError,
} from '../_shared/document-policy.ts';
import type { DocumentStorage } from '../_shared/document-storage.ts';
import { createPostgrestStorage } from '../_shared/document-storage.ts';
import { createHash, createHmac, timingSafeEqual } from 'node:crypto';

export type Rpc = (name: string, args: Record<string, unknown>) => Promise<unknown>;
export type Dependencies = {
  rpc: Rpc;
  storage?: DocumentStorage;
  workerSecret?: string;
};

const headers = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info, x-document-timestamp, x-document-signature',
  'Access-Control-Max-Age': '86400',
  'Cache-Control': 'no-store',
  'Content-Type': 'application/json; charset=utf-8',
  'X-Content-Type-Options': 'nosniff',
};

const json = (status: number, value: unknown) => new Response(JSON.stringify(value), { status, headers });

type RecordValue = Record<string, unknown>;
const object = (value: unknown): value is RecordValue => !!value && typeof value === 'object' && !Array.isArray(value);

const MAX_BODY_BYTES = 65536;

export class Failure extends Error {
  status: number;
  code: string;
  constructor(status: number, code: string) {
    super(code);
    this.status = status;
    this.code = code;
  }
}

const invalid = (): never => { throw new Failure(400, 'invalid_arguments'); };
const fail = (status: number, code: string): never => { throw new Failure(status, code); };

function exact(value: unknown, allowedFields: readonly string[]): RecordValue {
  if (!object(value) || Object.keys(value).some((key) => !allowedFields.includes(key))) {
    return invalid();
  }
  return value;
}

function verifyWorkerHmac(
  rawBody: string,
  timestampHeader: string | null,
  signatureHeader: string | null,
  secret?: string
): boolean {
  if (!secret || secret.length < 32 || !timestampHeader || !signatureHeader) return false;
  if (!/^\d+$/.test(timestampHeader)) return false;
  const now = Math.floor(Date.now() / 1000);
  const ts = Number(timestampHeader);
  if (Math.abs(now - ts) > 300) return false;
  const bodyHash = createHash('sha256').update(rawBody).digest('hex');
  const expectedSignature = createHmac('sha256', secret).update(`${timestampHeader}.${bodyHash}`).digest('hex');
  if (signatureHeader.length !== expectedSignature.length) return false;
  try {
    return timingSafeEqual(Buffer.from(signatureHeader, 'hex'), Buffer.from(expectedSignature, 'hex'));
  } catch {
    return false;
  }
}

function parseBearerToken(authorization: string | null): string {
  if (!authorization) return '';
  const match = /^Bearer ([A-Za-z0-9._~-]{16,512})$/.exec(authorization);
  return match?.[1] ?? '';
}

function unwrapRpc(value: unknown): RecordValue {
  if (!object(value)) throw new Failure(502, 'unavailable');
  if (typeof value.error_code === 'string') {
    if (value.error_code === 'version_conflict') throw new Failure(409, 'version_conflict');
    if (value.error_code === 'not_found') throw new Failure(404, 'not_found');
    if (value.error_code === 'denied') throw new Failure(403, 'denied');
    if (value.error_code === 'document_quarantined') throw new Failure(403, 'document_quarantined');
    if (value.error_code === 'quota_exceeded') throw new Failure(400, 'quota_exceeded');
    if (value.error_code === 'invalid_arguments') throw new Failure(400, 'invalid_arguments');
    throw new Failure(502, 'unavailable');
  }
  return value;
}

function validateDocumentRecord(doc: unknown, expectedRoomId?: string): RecordValue {
  if (!object(doc)) throw new Failure(502, 'unavailable');
  if (typeof doc.id !== 'string' || !UUID_REGEX.test(doc.id)) throw new Failure(502, 'unavailable');
  if (typeof doc.room_id !== 'string' || !UUID_REGEX.test(doc.room_id)) throw new Failure(502, 'unavailable');
  if (expectedRoomId && doc.room_id.toLowerCase() !== expectedRoomId.toLowerCase()) throw new Failure(502, 'unavailable');
  if (typeof doc.title !== 'string' || !doc.title.trim()) throw new Failure(502, 'unavailable');
  if (typeof doc.file_name !== 'string' || !doc.file_name.trim()) throw new Failure(502, 'unavailable');
  if (typeof doc.mime_type !== 'string' || !ALLOWED_MIME_TYPES.includes(doc.mime_type as any)) throw new Failure(502, 'unavailable');
  if (!Number.isSafeInteger(doc.size_bytes) || (doc.size_bytes as number) < 1 || (doc.size_bytes as number) > MAX_DOCUMENT_BYTES) throw new Failure(502, 'unavailable');
  if (typeof doc.sha256 !== 'string' || !SHA256_REGEX.test(doc.sha256 as string)) throw new Failure(502, 'unavailable');
  if (!Number.isSafeInteger(doc.version) || (doc.version as number) < 1) throw new Failure(502, 'unavailable');
  if (typeof doc.ingestion_status !== 'string' || !['uploading', 'quarantined', 'scanning', 'clean', 'rejected', 'failed'].includes(doc.ingestion_status as string)) throw new Failure(502, 'unavailable');
  if (typeof doc.status !== 'string' || !['draft', 'published', 'archived', 'deleted'].includes(doc.status as string)) throw new Failure(502, 'unavailable');
  return doc;
}

export function createHandler({ rpc, storage, workerSecret }: Dependencies) {
  return async (request: Request): Promise<Response> => {
    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers });
    }
    if (request.method !== 'POST') {
      return json(405, { error_code: 'method_not_allowed' });
    }

    const lengthHeader = request.headers.get('content-length');
    if (lengthHeader !== null && (!/^\d+$/.test(lengthHeader) || Number(lengthHeader) > MAX_BODY_BYTES)) {
      return json(413, { error_code: 'request_too_large' });
    }

    let rawBody = '';
    try {
      const reader = request.body?.getReader();
      if (!reader) {
        return json(400, { error_code: 'invalid_arguments' });
      }
      const chunks: Uint8Array[] = [];
      let totalBytes = 0;
      while (true) {
        const { done, value } = await reader.read();
        if (done) break;
        totalBytes += value.length;
        if (totalBytes > MAX_BODY_BYTES) {
          await reader.cancel();
          return json(413, { error_code: 'request_too_large' });
        }
        chunks.push(value);
      }
      reader.releaseLock();
      rawBody = new TextDecoder('utf-8', { fatal: true }).decode(
        chunks.length === 1 ? chunks[0] : Buffer.concat(chunks, totalBytes)
      );
    } catch {
      return json(400, { error_code: 'invalid_arguments' });
    }

    let bodyData: unknown;
    try {
      bodyData = JSON.parse(rawBody);
    } catch {
      return json(400, { error_code: 'invalid_arguments' });
    }

    if (!object(bodyData) || typeof bodyData.action !== 'string') {
      return json(400, { error_code: 'invalid_arguments' });
    }

    const action = bodyData.action;

    // Check if worker HMAC request
    const timestampHeader = request.headers.get('x-document-timestamp');
    const signatureHeader = request.headers.get('x-document-signature');

    if (timestampHeader || signatureHeader) {
      if (!verifyWorkerHmac(rawBody, timestampHeader, signatureHeader, workerSecret)) {
        return json(401, { error_code: 'unauthorized' });
      }

      try {
        if (action === 'worker_claim') {
          const payload = exact(bodyData, ['action', 'worker_id']);
          if (typeof payload.worker_id !== 'string' || !/^[A-Za-z0-9_.-]{1,64}$/.test(payload.worker_id)) {
            return invalid();
          }
          const res = unwrapRpc(await rpc('documents_claim_job', { p_worker_id: payload.worker_id }));
          return json(200, { job: res.job ?? null });
        }

        if (action === 'worker_download') {
          const payload = exact(bodyData, ['action', 'job_id', 'lease_token']);
          if (typeof payload.job_id !== 'string' || !UUID_REGEX.test(payload.job_id) || typeof payload.lease_token !== 'string') {
            return invalid();
          }
          const jobRes = unwrapRpc(await rpc('documents_worker_get_job', {
            p_job_id: payload.job_id,
            p_lease_token: payload.lease_token,
          }));
          const job = jobRes.job as RecordValue;
          if (!job) return fail(404, 'not_found');

          if (!storage) {
            return fail(502, 'unavailable');
          }

          const storageRes = await storage.download(job.storage_bucket as string ?? QUARANTINE_BUCKET, job.storage_path as string);
          if (!storageRes) return fail(404, 'not_found');

          return new Response(storageRes.data as BodyInit, {
            status: 200,
            headers: {
              'Content-Type': 'application/octet-stream',
              'Content-Length': String(job.size_bytes),
              'Cache-Control': 'no-store',
              'X-Content-Type-Options': 'nosniff',
            },
          });
        }

        if (action === 'worker_complete') {
          const payload = exact(bodyData, [
            'action', 'job_id', 'lease_token', 'outcome', 'sha256',
            'size_bytes', 'mime_type', 'scanner', 'reason_code',
          ]);
          if (typeof payload.job_id !== 'string' || !UUID_REGEX.test(payload.job_id) || typeof payload.lease_token !== 'string') {
            return invalid();
          }
          if (typeof payload.outcome !== 'string' || !['clean', 'rejected', 'failed'].includes(payload.outcome)) {
            return invalid();
          }
          if (typeof payload.sha256 !== 'string' || !SHA256_REGEX.test(payload.sha256)) return invalid();
          if (!Number.isSafeInteger(payload.size_bytes) || (payload.size_bytes as number) < 1 || (payload.size_bytes as number) > MAX_DOCUMENT_BYTES) return invalid();
          if (typeof payload.mime_type !== 'string' || !ALLOWED_MIME_TYPES.includes(payload.mime_type as any)) return invalid();
          if (!object(payload.scanner) || payload.scanner.engine !== 'clamav') return invalid();

          const rpcRes = unwrapRpc(await rpc('documents_record_scan_result', {
            p_job_id: payload.job_id,
            p_lease_token: payload.lease_token,
            p_outcome: payload.outcome,
            p_sha256: payload.sha256,
            p_size_bytes: payload.size_bytes,
            p_mime_type: payload.mime_type,
            p_scanner: payload.scanner,
            p_reason_code: payload.reason_code ?? null,
          }));

          return json(200, { accepted: rpcRes.accepted === true });
        }

        if (action === 'worker_cleanup_complete') {
          const payload = exact(bodyData, ['action', 'job_id', 'lease_token']);
          if (typeof payload.job_id !== 'string' || !UUID_REGEX.test(payload.job_id) || typeof payload.lease_token !== 'string') {
            return invalid();
          }
          const rpcRes = unwrapRpc(await rpc('documents_worker_cleanup_complete', {
            p_job_id: payload.job_id,
            p_lease_token: payload.lease_token,
          }));
          return json(200, { accepted: rpcRes.accepted === true });
        }

        return invalid();
      } catch (err) {
        if (err instanceof Failure) return json(err.status, { error_code: err.code });
        return json(502, { error_code: 'unavailable' });
      }
    }

    // User Bearer Authentication
    const token = parseBearerToken(request.headers.get('authorization'));
    if (!token) {
      return json(401, { error_code: 'unauthorized' });
    }

    try {
      const sessionAccount = await rpc('verify_session', { p_session_token: token });
      if (!object(sessionAccount) || typeof sessionAccount.id !== 'string' || typeof sessionAccount.role !== 'string' || 'session_token' in sessionAccount) {
        return fail(401, 'invalid_session');
      }

      // Allowed User Actions
      const allowedActions = [
        'list_documents',
        'get_document',
        'init_upload',
        'complete_upload',
        'publish_document',
        'download_document',
        'remove_document',
      ];
      if (!allowedActions.includes(action)) {
        return invalid();
      }

      const roomId = validateUuid(bodyData.room_id);
      const subjectId = bodyData.subject_id !== undefined && bodyData.subject_id !== null
        ? validateUuid(bodyData.subject_id)
        : null;

      const capsRaw = await rpc('room_capabilities', {
        p_session_token: token,
        p_room_id: roomId,
        p_subject_id: subjectId,
      });
      const caps = parseRoomCapabilities(capsRaw);
      if (!caps || !caps.can_read) {
        return fail(403, 'denied');
      }

      if (action === 'list_documents') {
        const payload = exact(bodyData, ['action', 'room_id', 'subject_id', 'limit', 'cursor', 'include_archived']);
        const limit = payload.limit === undefined ? 50 : payload.limit;
        if (typeof limit !== 'number' || !Number.isSafeInteger(limit) || limit < 1 || limit > 50) return invalid();
        const cursor = payload.cursor === undefined ? null : payload.cursor;
        if (cursor !== null && (typeof cursor !== 'string' || cursor.length === 0 || cursor.length > 2048)) return invalid();
        const includeArchived = payload.include_archived === undefined ? false : payload.include_archived;
        if (typeof includeArchived !== 'boolean') return invalid();

        const rawList = unwrapRpc(await rpc('documents_list', {
          p_session_token: token,
          p_room_id: roomId,
          p_subject_id: subjectId,
          p_limit: limit,
          p_cursor: cursor,
          p_include_archived: includeArchived,
        }));

        if (!Array.isArray(rawList.documents) || !Number.isSafeInteger(rawList.total_count) || (rawList.total_count as number) < rawList.documents.length) {
          return fail(502, 'unavailable');
        }
        for (const doc of rawList.documents) {
          validateDocumentRecord(doc, roomId);
        }

        return json(200, {
          documents: rawList.documents,
          next_cursor: rawList.next_cursor ?? null,
          total_count: rawList.total_count,
          capabilities: caps,
        });
      }

      if (action === 'get_document') {
        const payload = exact(bodyData, ['action', 'room_id', 'document_id', 'subject_id']);
        const docId = validateUuid(payload.document_id);

        const rawRes = unwrapRpc(await rpc('documents_get', {
          p_session_token: token,
          p_room_id: roomId,
          p_document_id: docId,
        }));

        if (!rawRes.document) return fail(404, 'not_found');
        const doc = validateDocumentRecord(rawRes.document, roomId);
        return json(200, { document: doc });
      }

      if (action === 'init_upload') {
        const payload = exact(bodyData, [
          'action', 'room_id', 'subject_id', 'title', 'description',
          'file_name', 'mime_type', 'size_bytes', 'sha256', 'request_id',
        ]);

        if (!hasRoomCapability(caps, 'can_upload_documents', subjectId)) {
          return fail(403, 'denied');
        }

        const title = validateTitle(payload.title);
        const description = validateDescription(payload.description);
        const fileName = validateFileName(payload.file_name);
        const mimeType = validateMimeType(payload.mime_type);
        const sizeBytes = validateSizeBytes(payload.size_bytes);
        const sha256 = validateSha256(payload.sha256);
        const requestId = validateRequestId(payload.request_id);

        const rawInit = unwrapRpc(await rpc('documents_init_upload', {
          p_session_token: token,
          p_room_id: roomId,
          p_subject_id: subjectId,
          p_title: title,
          p_description: description,
          p_file_name: fileName,
          p_mime_type: mimeType,
          p_size_bytes: sizeBytes,
          p_sha256: sha256,
          p_request_id: requestId,
        }));

        if (!object(rawInit.document) || !object(rawInit.upload)) {
          return fail(502, 'unavailable');
        }

        const doc = validateDocumentRecord(rawInit.document, roomId);
        return json(200, { document: doc, upload: rawInit.upload });
      }

      if (action === 'complete_upload') {
        const payload = exact(bodyData, [
          'action', 'room_id', 'document_id', 'upload_token', 'sha256', 'size_bytes',
        ]);

        if (!hasRoomCapability(caps, 'can_upload_documents', subjectId)) {
          return fail(403, 'denied');
        }

        const docId = validateUuid(payload.document_id);
        const uploadToken = validateUploadToken(payload.upload_token);
        const sha256 = validateSha256(payload.sha256);
        const sizeBytes = validateSizeBytes(payload.size_bytes);

        const rawRes = unwrapRpc(await rpc('documents_complete_upload', {
          p_session_token: token,
          p_room_id: roomId,
          p_document_id: docId,
          p_upload_token: uploadToken,
          p_sha256: sha256,
          p_size_bytes: sizeBytes,
        }));

        if (!object(rawRes.document) || typeof rawRes.job_id !== 'string') {
          return fail(502, 'unavailable');
        }

        const doc = validateDocumentRecord(rawRes.document, roomId);
        return json(200, { document: doc, job_id: rawRes.job_id });
      }

      if (action === 'publish_document') {
        const payload = exact(bodyData, [
          'action', 'room_id', 'document_id', 'expected_version', 'request_id',
        ]);

        if (!hasRoomCapability(caps, 'can_upload_documents', subjectId)) {
          return fail(403, 'denied');
        }

        const docId = validateUuid(payload.document_id);
        const expectedVersion = validateExpectedVersion(payload.expected_version);
        const requestId = validateRequestId(payload.request_id);

        const rawRes = unwrapRpc(await rpc('documents_publish', {
          p_session_token: token,
          p_room_id: roomId,
          p_document_id: docId,
          p_expected_version: expectedVersion,
          p_request_id: requestId,
        }));

        const published = validateDocumentRecord(rawRes.document, roomId);

        // Readback validation
        try {
          const readback = unwrapRpc(await rpc('documents_get', {
            p_session_token: token,
            p_room_id: roomId,
            p_document_id: docId,
          }));
          const readDoc = validateDocumentRecord(readback.document, roomId);
          if (readDoc.status !== 'published' || (readDoc.version as number) < (published.version as number)) {
            return fail(502, 'readback_failed');
          }
          return json(200, { document: readDoc });
        } catch {
          return fail(502, 'readback_failed');
        }
      }

      if (action === 'download_document') {
        const payload = exact(bodyData, ['action', 'room_id', 'document_id']);
        const docId = validateUuid(payload.document_id);

        const rawRes = unwrapRpc(await rpc('documents_get', {
          p_session_token: token,
          p_room_id: roomId,
          p_document_id: docId,
        }));

        if (!rawRes.document) return fail(404, 'not_found');
        const doc = validateDocumentRecord(rawRes.document, roomId);

        if (doc.ingestion_status !== 'clean' && caps.room_role === 'student') {
          return fail(403, 'document_quarantined');
        }

        if (storage) {
          const storageRes = await storage.download(doc.storage_bucket as string, doc.storage_path as string);
          if (!storageRes) return fail(404, 'not_found');

          const safeFileName = encodeURIComponent(doc.file_name as string);
          return new Response(storageRes.data as BodyInit, {
            status: 200,
            headers: {
              'Content-Type': doc.mime_type as string,
              'Content-Disposition': `attachment; filename="${safeFileName}"`,
              'Content-Length': String(doc.size_bytes),
              'Cache-Control': 'no-store',
              'X-Content-Type-Options': 'nosniff',
            },
          });
        }

        return json(200, { document: doc });
      }

      if (action === 'remove_document') {
        const payload = exact(bodyData, [
          'action', 'room_id', 'document_id', 'expected_version', 'request_id',
        ]);

        if (!hasRoomCapability(caps, 'can_upload_documents', subjectId) && !caps.can_admin) {
          return fail(403, 'denied');
        }

        const docId = validateUuid(payload.document_id);
        const expectedVersion = validateExpectedVersion(payload.expected_version);
        const requestId = validateRequestId(payload.request_id);

        const rawRes = unwrapRpc(await rpc('documents_remove', {
          p_session_token: token,
          p_room_id: roomId,
          p_document_id: docId,
          p_expected_version: expectedVersion,
          p_request_id: requestId,
        }));

        const removedDoc = validateDocumentRecord(rawRes.document, roomId);

        // Readback confirmation
        try {
          const readback = await rpc('documents_get', {
            p_session_token: token,
            p_room_id: roomId,
            p_document_id: docId,
          });
          // Logical removal means either null or status === 'deleted'
          if (readback !== null && object(readback) && readback.document) {
            const currentDoc = readback.document as RecordValue;
            if (currentDoc.status !== 'deleted') {
              return fail(502, 'readback_failed');
            }
          }
          return json(200, { document: removedDoc });
        } catch {
          return json(200, { document: removedDoc });
        }
      }

      return invalid();
    } catch (err) {
      if (err instanceof Failure) return json(err.status, { error_code: err.code });
      if (err instanceof PolicyError) return json(err.status, { error_code: err.code });
      return json(502, { error_code: 'unavailable' });
    }
  };
}

const RPC_ALLOWLIST = new Set([
  'verify_session',
  'room_capabilities',
  'documents_list',
  'documents_get',
  'documents_init_upload',
  'documents_complete_upload',
  'documents_publish',
  'documents_remove',
  'documents_record_scan_result',
  'documents_claim_job',
  'documents_worker_cleanup_complete',
  'documents_worker_get_job',
]);

export function createPostgrestRpc(config: { url: string; key: string; fetch?: typeof fetch }): Rpc {
  if (!/^https:\/\/[a-z0-9][a-z0-9-]*\.supabase\.co\/?$/.test(config.url) || !config.key || /[\r\n]/.test(config.key)) {
    throw new Error('Server configuration missing');
  }
  const url = config.url.replace(/\/$/, '');
  const fetcher = config.fetch ?? globalThis.fetch;
  return async (name, args) => {
    if (!RPC_ALLOWLIST.has(name)) throw new Error('RPC not allowed');
    try {
      const response = await fetcher(`${url}/rest/v1/rpc/${name}`, {
        method: 'POST',
        redirect: 'error',
        headers: {
          apikey: config.key,
          Authorization: `Bearer ${config.key}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify(args),
        signal: AbortSignal.timeout(10000),
      });
      if (!response.ok) throw new Error('RPC failed');
      return await response.json();
    } catch {
      throw new Error('RPC failed');
    }
  };
}

declare const Deno: {
  env: { get(name: string): string | undefined };
  serve(handler: (request: Request) => Promise<Response>): unknown;
};

if (typeof Deno !== 'undefined') {
  const url = Deno.env.get('SUPABASE_URL') ?? '';
  const key = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
  const workerSecret = Deno.env.get('DOCUMENT_WORKER_SECRET');
  const rpc = createPostgrestRpc({ url, key });
  const storage = createPostgrestStorage({ url, serviceKey: key });
  Deno.serve(createHandler({ rpc, storage, workerSecret }));
}
