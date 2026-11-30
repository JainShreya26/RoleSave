import { useEffect, useState, type FormEvent } from "react";
import type { Session } from "@supabase/supabase-js";
import roleSaveLogo from "./assets/rolesave-logo.png";
import "./App.css";
import { markApplicationApplied, readPageMetadata, type PageMetadata } from "./capture";
import {
  clearPendingApplication,
  findPendingForPage,
  pendingStorageKey,
  readPendingApplications,
  type PendingApplication,
} from "./pending";
import {
  connectionMessage,
  describeError,
  isConnectionError,
  readSaveAttempts,
  removeSaveAttempt,
  requestSave,
  saveAttemptsStorageKey,
  type SaveAttempt,
} from "./saves";
import {
  fetchServerConfig,
  forgetServerConfig,
  normalizeServerAddress,
  originPatterns,
  readServerConfig,
  saveServerConfig,
  ServerAddressError,
  type ServerConfig,
} from "./server";
import { supabaseFor } from "./supabase";

// Development builds suggest the local dashboard. A release suggests nothing.
const suggestedServer = import.meta.env.VITE_DEFAULT_SERVER_URL as string;

export default function App() {
  // Undefined while the saved server is being read.
  const [server, setServer] = useState<ServerConfig | null | undefined>(undefined);

  useEffect(() => {
    void readServerConfig().then(setServer);
  }, []);

  if (server === undefined) return <main className="popup" aria-busy="true" />;
  if (!server) return <ConnectServer onConnected={setServer} />;
  return (
    <Tracker
      // A different server has different accounts, so everything starts over.
      key={server.supabaseUrl}
      server={server}
      onChangeServer={async () => {
        await forgetServerConfig(server);
        setServer(null);
      }}
    />
  );
}

function BrandHeader({ children }: { children?: React.ReactNode }) {
  return (
    <header className="brand-row">
      <div className="brand-lockup">
        <img className="brand-logo" src={roleSaveLogo} alt="RoleSave" width={420} height={98} />
        <small>Application Tracker</small>
      </div>
      {children}
    </header>
  );
}

async function missingAccess(config: ServerConfig) {
  const needed = originPatterns(config.supabaseUrl);
  const missing: string[] = [];
  for (const origin of needed) {
    if (!(await chrome.permissions.contains({ origins: [origin] }))) missing.push(origin);
  }
  return missing;
}

function ConnectServer({ onConnected }: { onConnected: (config: ServerConfig) => void }) {
  const [address, setAddress] = useState(suggestedServer);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  // Set when the server keeps its database at a second address, which needs
  // its own permission and so its own click.
  const [pending, setPending] = useState<{ config: ServerConfig; origins: string[] } | null>(null);

  async function finish(config: ServerConfig) {
    await saveServerConfig(config);
    onConnected(config);
  }

  function explain(caught: unknown) {
    setError(caught instanceof ServerAddressError ? caught.message : "RoleSave couldn't connect to that server. Try again.");
  }

  function connect(event: FormEvent) {
    event.preventDefault();
    setError("");
    let origin: string;
    try {
      origin = normalizeServerAddress(address);
    } catch (caught) {
      explain(caught);
      return;
    }
    // Chrome only shows the permission prompt during the click itself, so ask
    // before waiting on anything.
    const allowed = chrome.permissions.request({ origins: originPatterns(origin) });
    setBusy(true);
    void (async () => {
      try {
        if (!(await allowed)) {
          throw new ServerAddressError("RoleSave needs your permission to reach this server. Click Connect, then Allow.");
        }
        const config = await fetchServerConfig(origin);
        const missing = await missingAccess(config);
        if (missing.length > 0) setPending({ config, origins: missing });
        else await finish(config);
      } catch (caught) {
        explain(caught);
      } finally {
        setBusy(false);
      }
    })();
  }

  function allowDatabase() {
    if (!pending) return;
    setError("");
    const allowed = chrome.permissions.request({ origins: pending.origins });
    setBusy(true);
    void (async () => {
      try {
        if (!(await allowed)) {
          throw new ServerAddressError("RoleSave can't save jobs without reaching your server's database. Click Allow access to try again.");
        }
        await finish(pending.config);
      } catch (caught) {
        explain(caught);
      } finally {
        setBusy(false);
      }
    })();
  }

  return (
    <main className="popup">
      <BrandHeader />
      {pending ? (
        <>
          <section className="page-card">
            <span className="label">One more step</span>
            <strong>Allow access to your database</strong>
            <p>Your server keeps its data at {new URL(pending.config.supabaseUrl).host}.</p>
          </section>
          <button className="primary" disabled={busy} onClick={allowDatabase}>{busy ? "Connecting…" : "Allow access"}</button>
          <button className="link-button" disabled={busy} onClick={() => setPending(null)}>Use a different server</button>
        </>
      ) : (
        <form onSubmit={connect}>
          <section className="page-card">
            <span className="label">Connect server</span>
            <strong>Where is your RoleSave?</strong>
            <p className="wrap">Enter the address you open your RoleSave dashboard at.</p>
          </section>
          <label>Server address<input autoFocus inputMode="url" placeholder="rolesave.example.com" spellCheck={false} value={address} onChange={(event) => setAddress(event.target.value)} required /></label>
          <button className="primary" disabled={busy}>{busy ? "Connecting…" : "Connect"}</button>
          <p className="hint">Chrome will ask to let RoleSave reach this address. It reaches nothing else.</p>
        </form>
      )}
      {error ? <p className="message error" role="alert">{error}</p> : null}
    </main>
  );
}

function Tracker({ onChangeServer, server }: { onChangeServer: () => Promise<void>; server: ServerConfig }) {
  const supabase = supabaseFor(server);
  const webAppUrl = server.siteUrl;
  const [session, setSession] = useState<Session | null>(null);
  const [metadata, setMetadata] = useState<PageMetadata | null>(null);
  const [pageError, setPageError] = useState("");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [busy, setBusy] = useState(true);
  const [message, setMessage] = useState("");
  const [messageIsError, setMessageIsError] = useState(false);
  const [pending, setPending] = useState<PendingApplication[]>([]);
  const [attempts, setAttempts] = useState<SaveAttempt[]>([]);
  const [saved, setSaved] = useState<PendingApplication | null>(null);
  const [appliedId, setAppliedId] = useState<string | null>(null);
  const [saveFormRequested, setSaveFormRequested] = useState(false);
  const userId = session?.user.id;

  useEffect(() => {
    let active = true;
    void supabase.auth.getSession().then(({ data }) => {
      if (active) {
        setSession(data.session);
        if (!data.session) setBusy(false);
      }
    });
    const { data: listener } = supabase.auth.onAuthStateChange((_event, nextSession) => setSession(nextSession));
    return () => {
      active = false;
      listener.subscription.unsubscribe();
    };
  }, [supabase]);

  // Depends on the user rather than the session, because a token refresh
  // replaces the session and must not overwrite fields the user has edited.
  useEffect(() => {
    if (!userId) return;

    void chrome.action.setBadgeText({ text: "" });
    const refreshLists = async () => {
      setPending(await readPendingApplications(userId));
      setAttempts(await readSaveAttempts(userId));
    };
    // A save keeps running after the popup closes, so a reopened popup watches
    // the background finish it.
    const onStorageChange = (changes: Record<string, unknown>, area: string) => {
      if (area === "local" && (pendingStorageKey in changes || saveAttemptsStorageKey in changes)) void refreshLists();
    };
    chrome.storage.onChanged.addListener(onStorageChange);

    void (async () => {
      await refreshLists();
      try {
        setMetadata(await readPageMetadata());
      } catch (error) {
        setPageError(error instanceof Error ? error.message : "Could not read this page.");
      }
    })().finally(() => setBusy(false));

    return () => chrome.storage.onChanged.removeListener(onStorageChange);
  }, [userId]);

  const pageAttempt = attempts.find((attempt) => attempt.url === metadata?.url);
  const pageIsSaving = pageAttempt?.status === "saving";
  const pageSaveFailed = pageAttempt?.status === "failed";
  const otherFailedAttempts = attempts.filter((attempt) => attempt.status === "failed" && attempt !== pageAttempt);

  async function signOut() {
    setPending([]);
    setAttempts([]);
    setSaved(null);
    setAppliedId(null);
    setMetadata(null);
    setPageError("");
    setMessage("");
    await supabase.auth.signOut();
  }

  async function signIn(event: FormEvent) {
    event.preventDefault();
    setBusy(true);
    setMessage("");
    setMessageIsError(false);
    const { error } = await supabase.auth.signInWithPassword({ email, password });
    if (error) {
      setMessage(
        isConnectionError(error)
          ? connectionMessage
          : error.code === "email_not_confirmed"
          ? "Confirm your email address first, then sign in."
          : error.status === 429 || error.code?.startsWith("over_")
            ? "Too many attempts. Please wait a few minutes and try again."
            : "Email or password is incorrect.",
      );
      setMessageIsError(true);
      setBusy(false);
    }
  }

  async function saveJob() {
    if (!metadata) return;
    setBusy(true);
    setMessageIsError(false);
    setMessage("Capturing this page…");
    try {
      const result = await requestSave({
        company: metadata.company,
        // A retry reuses its key, so it continues the same capture session.
        idempotencyKey: pageAttempt?.idempotencyKey ?? crypto.randomUUID(),
        jobId: metadata.jobId,
        position: metadata.position,
        tabId: metadata.tabId,
        type: "rolesave.save-job",
        url: metadata.url,
      });
      if (result.ok) {
        setSaved(result.item);
        // A posting saved before already has its capture, so no new PDF is coming.
        setMessage(result.reused ? "" : "The PDF is being prepared in the background.");
      } else {
        setMessageIsError(true);
        setMessage(result.error);
      }
    } catch (error) {
      setMessageIsError(true);
      setMessage(describeError(error, "The job could not be saved."));
    } finally {
      setBusy(false);
    }
  }

  async function markAsApplied(applicationId: string) {
    setBusy(true);
    setMessageIsError(false);
    setMessage("Updating application status…");
    try {
      const outcome = await markApplicationApplied(applicationId, supabase);
      await clearPendingApplication(applicationId);
      if (outcome === "applied") {
        setAppliedId(applicationId);
        setMessage("Marked as applied and added to the timeline.");
      } else if (outcome === "later-stage") {
        setMessage("This application is already past Applied, so nothing changed.");
      } else {
        setMessage("This application is no longer on your dashboard, so it was removed from this list.");
      }
    } catch (error) {
      setMessageIsError(true);
      setMessage(describeError(error, "The application status could not be updated."));
    } finally {
      setBusy(false);
    }
  }

  async function dismissPending(applicationId: string) {
    setBusy(true);
    setMessage("");
    await clearPendingApplication(applicationId);
    setBusy(false);
  }

  const matchingPending = findPendingForPage(pending, metadata);
  // A page that may not be a job, such as a "thanks for applying" page, should
  // not push the in-progress applications aside.
  const saveFormOpen =
    pending.length === 0 ||
    Boolean(pageAttempt) ||
    (metadata !== null && (saveFormRequested || (!matchingPending && !metadata.uncertain)));
  const leadPending = matchingPending ?? (saveFormOpen ? undefined : pending[0]);
  const otherPending = pending.filter((item) => item !== leadPending);

  return (
    <main className="popup">
      <BrandHeader>
        {session ? <button className="text-button" onClick={() => void signOut()}>Sign out</button> : null}
      </BrandHeader>

      {!session ? (
        <form onSubmit={signIn}>
          <section className="page-card">
            <span className="label">Connect account</span>
            <strong>Sign in with your RoleSave account</strong>
            <p>Use the same email and password as the dashboard.</p>
          </section>
          <label>Email<input type="email" autoComplete="email" value={email} onChange={(event) => setEmail(event.target.value)} required /></label>
          <label>Password<input type="password" autoComplete="current-password" minLength={8} value={password} onChange={(event) => setPassword(event.target.value)} required /></label>
          <button className="primary" disabled={busy}>{busy ? "Signing in…" : "Sign in"}</button>
          <p className="hint">
            <a href={`${webAppUrl}/auth/forgot-password`} rel="noreferrer" target="_blank">Forgot password?</a>
            {" · "}
            <a href={`${webAppUrl}/auth`} rel="noreferrer" target="_blank">Create account</a>
          </p>
          <p className="hint server-hint">
            Server: {new URL(webAppUrl).host}
            {" · "}
            <button className="inline-link" disabled={busy} type="button" onClick={() => void onChangeServer()}>Change</button>
          </p>
        </form>
      ) : saved ? (
        <>
          <section className="page-card success-card">
            <span className="label">Job description saved</span>
            <strong>{saved.company} · {saved.position}</strong>
            <p>Continue on the employer site. Open RoleSave again after you submit the application.</p>
          </section>
          <button className="primary" onClick={() => window.close()}>Continue to application</button>
        </>
      ) : appliedId ? (
        <>
          <section className="page-card success-card">
            <span className="label">Application recorded</span>
            <strong>Marked as applied</strong>
            <p>The application time and timeline event were saved.</p>
          </section>
          <button className="primary" onClick={() => void chrome.tabs.create({ url: `${webAppUrl}/dashboard/applications/${appliedId}` })}>Open saved application</button>
          <button
            className="link-button"
            onClick={() => {
              setAppliedId(null);
              setMessage("");
            }}
          >
            Back
          </button>
        </>
      ) : (
        <>
          {leadPending ? (
            <>
              <section className="page-card">
                <span className="label">Application in progress</span>
                <strong>{leadPending.company} · {leadPending.position}</strong>
                <p>After you submit on the employer site, return here to record it.</p>
              </section>
              <button className="primary" disabled={busy} onClick={() => void markAsApplied(leadPending.applicationId)}>{busy ? "Updating…" : "Mark as applied"}</button>
              <button className="pending-clear" disabled={busy} onClick={() => void dismissPending(leadPending.applicationId)}>I’m not applying to this job</button>
            </>
          ) : null}

          {metadata && !saveFormOpen ? (
            <button className="link-button" onClick={() => setSaveFormRequested(true)}>
              {matchingPending ? "This is a different job. Save it too" : "Save this page as a new job"}
            </button>
          ) : null}

          {saveFormOpen ? (
            <>
              <section className="page-card">
                <span className="label">Current page</span>
                <strong>{metadata?.title || (busy ? "Reading job page…" : "Job page")}</strong>
                <p>{metadata?.url || "Open a job posting in the active tab."}</p>
              </section>

              {metadata?.uncertain ? (
                <p className="warning" role="status">RoleSave couldn’t confirm this is a job posting. Check the company and position before saving.</p>
              ) : null}

              <label>Company<input maxLength={200} value={metadata?.company || ""} onChange={(event) => setMetadata((value) => value ? { ...value, company: event.target.value } : value)} disabled={!metadata || busy || pageIsSaving} /></label>
              <label>Position<input maxLength={300} value={metadata?.position || ""} onChange={(event) => setMetadata((value) => value ? { ...value, position: event.target.value } : value)} disabled={!metadata || busy || pageIsSaving} /></label>

              <button className="primary" onClick={() => void saveJob()} disabled={busy || pageIsSaving || !metadata || !metadata.company.trim() || !metadata.position.trim()}>
                {pageIsSaving ? "Saving…" : busy ? "Working…" : pageSaveFailed ? "Retry save" : "Save job description"}
              </button>
              {pageSaveFailed && !message ? <p className="message error">{pageAttempt.error}</p> : null}
            </>
          ) : null}

          {pageError && pending.length === 0 ? <p className="message error">{pageError}</p> : null}

          {otherPending.length > 0 ? (
            <section className="pending-list">
              <p className="pending-list-title">{leadPending ? "Also in progress" : "In progress"}</p>
              {otherPending.map((item) => (
                <div className="page-card" key={item.applicationId}>
                  <strong>{item.company} · {item.position}</strong>
                  <div className="pending-actions">
                    <button className="mark" disabled={busy} onClick={() => void markAsApplied(item.applicationId)}>Mark as applied</button>
                    <button className="dismiss" disabled={busy} onClick={() => void dismissPending(item.applicationId)}>Not applying</button>
                  </div>
                </div>
              ))}
            </section>
          ) : null}

          {otherFailedAttempts.length > 0 ? (
            <section className="pending-list">
              <p className="pending-list-title">Not saved</p>
              {otherFailedAttempts.map((attempt) => (
                <div className="page-card" key={attempt.idempotencyKey}>
                  <strong>{attempt.company} · {attempt.position}</strong>
                  <div className="pending-actions">
                    <button className="mark" onClick={() => void chrome.tabs.create({ url: attempt.url })}>Open page</button>
                    <button className="dismiss" onClick={() => void removeSaveAttempt(attempt.idempotencyKey)}>Dismiss</button>
                  </div>
                </div>
              ))}
            </section>
          ) : null}
        </>
      )}

      {message ? <p className={messageIsError ? "message error" : "message success"}>{message}</p> : null}
    </main>
  );
}
