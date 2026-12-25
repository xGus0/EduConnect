export const MAX_DOCUMENT_BYTES = 20 * 1024 * 1024; // 20 MiB = 20,971,520 bytes
export const ALLOWED_MIME_TYPES = Object.freeze(['application/pdf', 'text/plain'] as const);
export type AllowedMimeType = typeof ALLOWED_MIME_TYPES[number];

export const QUARANTINE_BUCKET = 'educonnect-documents-quarantine';
export const DOCUMENTS_BUCKET = 'educonnect-documents';

export const UUID_REGEX = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
export const SHA256_REGEX = /^[a-f0-9]{64}$/;
export const REQUEST_ID_REGEX = /^[A-Za-z0-9._:-]{8,128}$/;
export const UPLOAD_TOKEN_REGEX = /^[A-Za-z0-9._~-]{32,256}$/;

export class PolicyError extends Error {
  code: string;
  status: number;
  constructor(code: string, status = 400) {
    super(code);
    this.code = code;
    this.status = status;
  }
}

export function validateTitle(title: unknown): string {
  if (typeof title !== 'string' || !title.trim() || title.length > 160 || title.includes('\u0000')) {
    throw new PolicyError('invalid_arguments');
  }
  return title.trim();
}

export function validateDescription(desc: unknown): string {
  if (desc === undefined || desc === null) return '';
  if (typeof desc !== 'string' || desc.length > 8000 || desc.includes('\u0000')) {
    throw new PolicyError('invalid_arguments');
  }
  return desc;
}

export function validateFileName(name: unknown): string {
  if (typeof name !== 'string' || !name.trim() || name.length > 255 || name.includes('\u0000')) {
    throw new PolicyError('invalid_arguments');
  }
  const trimmed = name.trim();
  if (/[\/\\]|\.\./.test(trimmed)) {
    throw new PolicyError('invalid_arguments');
  }
  return trimmed;
}

export function validateMimeType(mime: unknown): AllowedMimeType {
  if (typeof mime !== 'string' || !ALLOWED_MIME_TYPES.includes(mime as AllowedMimeType)) {
    throw new PolicyError('invalid_arguments');
  }
  return mime as AllowedMimeType;
}

export function validateSizeBytes(size: unknown): number {
  if (typeof size !== 'number' || !Number.isSafeInteger(size) || size < 1 || size > MAX_DOCUMENT_BYTES) {
    throw new PolicyError('invalid_arguments');
  }
  return size;
}

export function validateSha256(hash: unknown): string {
  if (typeof hash !== 'string' || !SHA256_REGEX.test(hash.toLowerCase())) {
    throw new PolicyError('invalid_arguments');
  }
  return hash.toLowerCase();
}

export function validateRequestId(reqId: unknown): string {
  if (typeof reqId !== 'string' || !REQUEST_ID_REGEX.test(reqId)) {
    throw new PolicyError('invalid_arguments');
  }
  return reqId;
}

export function validateUuid(val: unknown): string {
  if (typeof val !== 'string' || !UUID_REGEX.test(val)) {
    throw new PolicyError('invalid_arguments');
  }
  return val;
}

export function validateUploadToken(val: unknown): string {
  if (typeof val !== 'string' || !UPLOAD_TOKEN_REGEX.test(val)) {
    throw new PolicyError('invalid_arguments');
  }
  return val;
}

export function validateExpectedVersion(v: unknown): number {
  if (typeof v !== 'number' || !Number.isSafeInteger(v) || v < 1 || v > 2147483647) {
    throw new PolicyError('invalid_arguments');
  }
  return v;
}
