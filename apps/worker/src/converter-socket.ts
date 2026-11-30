import http from "node:http";

/** What the converter prints in the PDF header. */
export interface CaptureMetadata {
  capturedAt: string;
  company: string;
  originalUrl: string;
  position: string;
}

export interface SidecarOptions {
  /** How long to keep trying while the converter restarts between pages. */
  connectTimeoutMs?: number;
  retryDelayMs?: number;
  timeoutMs?: number;
}

// Matches UNREADABLE_PAGE_EXIT_CODE in the converter, so failures read the same
// whichever way the converter runs.
const unreadablePageCode = 3;
const maxPdfBytes = 64 * 1024 * 1024;

interface SidecarResponse {
  body: Buffer;
  status: number;
}

function post(socketPath: string, mhtml: Buffer, metadata: string, timeoutMs: number) {
  return new Promise<SidecarResponse>((resolve, reject) => {
    const request = http.request({
      headers: {
        "Content-Length": mhtml.byteLength,
        "Content-Type": "multipart/related",
        "X-RoleSave-Metadata": metadata,
      },
      method: "POST",
      path: "/convert",
      socketPath,
    }, (response) => {
      const chunks: Buffer[] = [];
      let size = 0;
      response.on("data", (chunk: Buffer) => {
        size += chunk.byteLength;
        if (size > maxPdfBytes) request.destroy(new Error("The converter returned more data than a PDF can hold."));
        else chunks.push(chunk);
      });
      response.on("end", () => resolve({ body: Buffer.concat(chunks), status: response.statusCode ?? 0 }));
      response.on("error", reject);
    });
    // The converter sends nothing until the PDF is ready, so an idle socket
    // means the conversion itself is too slow.
    request.setTimeout(timeoutMs, () => {
      request.destroy(Object.assign(new Error("The converter took too long."), { killed: true }));
    });
    request.on("error", reject);
    request.end(mhtml);
  });
}

function isUnreachable(error: unknown) {
  const code = (error as { code?: unknown } | null)?.code;
  return code === "ENOENT" || code === "ECONNREFUSED";
}

/**
 * Converts a page with the converter sidecar. The sidecar has no network. It
 * listens on a Unix socket in a volume it shares only with the worker, and it
 * exits after every page so Docker restarts it fresh. Between pages the socket
 * is briefly missing, so connection failures are retried for a while.
 */
export async function convertWithSidecar(
  socketPath: string,
  mhtml: Buffer,
  metadata: CaptureMetadata,
  { connectTimeoutMs = 60_000, retryDelayMs = 500, timeoutMs = 120_000 }: SidecarOptions = {},
): Promise<Buffer> {
  const encodedMetadata = Buffer.from(JSON.stringify(metadata)).toString("base64url");
  const giveUpAt = Date.now() + connectTimeoutMs;

  for (;;) {
    let response: SidecarResponse;
    try {
      response = await post(socketPath, mhtml, encodedMetadata, timeoutMs);
    } catch (error) {
      if (isUnreachable(error) && Date.now() < giveUpAt) {
        await new Promise((resolve) => setTimeout(resolve, retryDelayMs));
        continue;
      }
      if (isUnreachable(error)) {
        throw Object.assign(new Error(`The converter is not answering on ${socketPath}.`), { syscall: "connect" });
      }
      throw error;
    }

    // Busy with another worker's page.
    if (response.status === 503 && Date.now() < giveUpAt) {
      await new Promise((resolve) => setTimeout(resolve, retryDelayMs));
      continue;
    }
    if (response.status === 200 && response.body.subarray(0, 5).toString() === "%PDF-") return response.body;
    if (response.status === 422) {
      throw Object.assign(new Error("The saved page had no readable text."), { code: unreadablePageCode });
    }
    if (response.status === 504) {
      throw Object.assign(new Error("The converter took too long."), { killed: true });
    }
    if (response.status === 503) {
      throw Object.assign(new Error("The converter stayed busy."), { syscall: "connect" });
    }
    throw new Error(`The converter failed with HTTP ${response.status}.`);
  }
}
