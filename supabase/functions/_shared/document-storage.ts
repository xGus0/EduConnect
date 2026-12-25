export interface StorageDownloadResult {
  data: Uint8Array | ReadableStream<Uint8Array>;
  size: number;
  contentType?: string;
}

export interface DocumentStorage {
  download(bucket: string, path: string): Promise<StorageDownloadResult | null>;
  upload(
    bucket: string,
    path: string,
    data: Uint8Array | ReadableStream<Uint8Array>,
    options?: { contentType?: string }
  ): Promise<{ error: Error | null }>;
  move(
    fromBucket: string,
    fromPath: string,
    toBucket: string,
    toPath: string
  ): Promise<{ error: Error | null }>;
  remove(bucket: string, paths: string[]): Promise<{ error: Error | null }>;
}

export function createPostgrestStorage(config: {
  url: string;
  serviceKey: string;
  fetch?: typeof fetch;
}): DocumentStorage {
  if (!/^https:\/\/[a-z0-9][a-z0-9-]*\.supabase\.co\/?$/.test(config.url) || !config.serviceKey || /[\r\n]/.test(config.serviceKey)) {
    throw new Error('Storage configuration missing');
  }
  const baseUrl = config.url.replace(/\/$/, '') + '/storage/v1';
  const fetcher = config.fetch ?? globalThis.fetch;
  const authHeaders = {
    apikey: config.serviceKey,
    Authorization: `Bearer ${config.serviceKey}`,
  };

  return {
    async download(bucket: string, path: string): Promise<StorageDownloadResult | null> {
      try {
        const encodedPath = path.split('/').map(encodeURIComponent).join('/');
        const res = await fetcher(`${baseUrl}/object/authenticated/${encodeURIComponent(bucket)}/${encodedPath}`, {
          method: 'GET',
          headers: authHeaders,
          signal: AbortSignal.timeout(15000),
        });
        if (res.status === 404) return null;
        if (!res.ok) throw new Error('storage_download_failed');
        const lengthHeader = res.headers.get('content-length');
        const size = lengthHeader ? parseInt(lengthHeader, 10) : 0;
        const contentType = res.headers.get('content-type') ?? undefined;
        return {
          data: res.body ?? new Uint8Array(),
          size,
          contentType,
        };
      } catch (err) {
        throw new Error('storage_download_failed');
      }
    },

    async upload(
      bucket: string,
      path: string,
      data: Uint8Array | ReadableStream<Uint8Array>,
      options?: { contentType?: string }
    ): Promise<{ error: Error | null }> {
      try {
        const encodedPath = path.split('/').map(encodeURIComponent).join('/');
        const headers: Record<string, string> = {
          ...authHeaders,
          'Content-Type': options?.contentType ?? 'application/octet-stream',
        };
        const res = await fetcher(`${baseUrl}/object/${encodeURIComponent(bucket)}/${encodedPath}`, {
          method: 'POST',
          headers,
          body: data as BodyInit,
          signal: AbortSignal.timeout(30000),
        });
        if (!res.ok) return { error: new Error('storage_upload_failed') };
        return { error: null };
      } catch (err) {
        return { error: new Error('storage_upload_failed') };
      }
    },

    async move(
      fromBucket: string,
      fromPath: string,
      toBucket: string,
      toPath: string
    ): Promise<{ error: Error | null }> {
      try {
        const res = await fetcher(`${baseUrl}/object/move`, {
          method: 'POST',
          headers: {
            ...authHeaders,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({
            bucketId: fromBucket,
            sourceKey: fromPath,
            destinationBucket: toBucket,
            destinationKey: toPath,
          }),
          signal: AbortSignal.timeout(15000),
        });
        if (!res.ok) return { error: new Error('storage_move_failed') };
        return { error: null };
      } catch (err) {
        return { error: new Error('storage_move_failed') };
      }
    },

    async remove(bucket: string, paths: string[]): Promise<{ error: Error | null }> {
      try {
        const res = await fetcher(`${baseUrl}/object/${encodeURIComponent(bucket)}`, {
          method: 'DELETE',
          headers: {
            ...authHeaders,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({ prefixes: paths }),
          signal: AbortSignal.timeout(15000),
        });
        if (!res.ok) return { error: new Error('storage_remove_failed') };
        return { error: null };
      } catch (err) {
        return { error: new Error('storage_remove_failed') };
      }
    },
  };
}
