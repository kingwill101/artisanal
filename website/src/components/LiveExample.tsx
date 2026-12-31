import React, {useCallback, useEffect, useId, useRef, useState} from 'react';
import useBaseUrl from '@docusaurus/useBaseUrl';
import styles from './LiveExample.module.css';

/** JS surface installed on globalThis by the generated Dart dispatcher. */
type LiveDemoHandle = {
  ready: () => Promise<void>;
  isReady: () => boolean;
  isFocused: () => boolean;
  exited: () => Promise<void>;
  focus: () => void;
  blur: () => void;
  stop: () => boolean;
};

type LiveDemoApi = {
  ids: string[];
  load: (id: string) => Promise<boolean>;
  start: (id: string, containerId: string) => Promise<LiveDemoHandle>;
};

type CompiledWasmApp = {
  instantiate: (
    imports: Record<string, unknown>,
    options: {
      loadDeferredModules: (
        names: string[],
        loadModule: (name: string, source: Response | ArrayBuffer) => Promise<void>,
      ) => Promise<void>;
    },
  ) => Promise<{invokeMain: (...args: unknown[]) => void}>;
};

type DartWasmModule = {
  compileStreaming?: (source: Promise<Response>) => Promise<CompiledWasmApp>;
  compile: (bytes: ArrayBuffer) => Promise<CompiledWasmApp>;
};

type LiveRuntime = {api: LiveDemoApi};

declare global {
  interface Window {
    artisanalLiveDemos?: LiveDemoApi;
  }
}

// One base wasm instance serves every live card on the page; each card still
// owns its own container, program, and lifecycle handle.
const runtimePromises = new Map<string, Promise<LiveRuntime>>();

async function compileApplication(
  module: DartWasmModule,
  wasmUrl: string,
): Promise<CompiledWasmApp> {
  if (typeof WebAssembly === 'undefined') {
    throw new Error('This browser does not support WebAssembly.');
  }
  if (
    typeof WebAssembly.compileStreaming === 'function' &&
    typeof module.compileStreaming === 'function'
  ) {
    try {
      return await module.compileStreaming(fetch(wasmUrl));
    } catch {
      // Static hosts often serve .wasm as application/octet-stream (or another
      // non-wasm MIME), which makes compileStreaming reject even though the
      // bytes are valid. Fall through to compiling the fetched bytes instead.
    }
  }
  const response = await fetch(wasmUrl);
  if (!response.ok) {
    throw new Error(`Failed to fetch live demo wasm (${response.status})`);
  }
  const bytes = await response.arrayBuffer();
  // The generated loader's compile() is WebAssembly.compile(bytes, builtins);
  // compiling from bytes avoids any HTTP MIME check.
  return module.compile(bytes);
}

// Cache-bust dispatcher assets by manifest content: after a deploy that
// seeds new demos, a returning visitor's cached loader would otherwise run
// the old dispatcher and fail with "Unknown live demo". The manifest is
// fetched no-store and hashed into a ?v= query for loader, base wasm, and
// deferred chunks.
async function fetchAssetVersion(baseUrl: URL): Promise<string> {
  try {
    const response = await fetch(new URL('manifest.json', baseUrl).href, {
      cache: 'no-store',
    });
    if (!response.ok) return '';
    const text = await response.text();
    let hash = 5381;
    for (let i = 0; i < text.length; i++) {
      hash = ((hash << 5) + hash + text.charCodeAt(i)) | 0;
    }
    return `?v=${(hash >>> 0).toString(36)}`;
  } catch {
    return '';
  }
}

async function loadRuntime(basePath: string): Promise<LiveRuntime> {
  const existing = runtimePromises.get(basePath);
  if (existing) return existing;
  const promise = (async () => {
    const baseUrl = new URL(basePath, window.location.href);
    const version = await fetchAssetVersion(baseUrl);
    const loaderUrl = new URL('live-demos.mjs', baseUrl).href + version;
    const wasmUrl = new URL('live-demos.wasm', baseUrl).href + version;
    const module = (await import(/* webpackIgnore: true */ loaderUrl)) as DartWasmModule;
    const app = await compileApplication(module, wasmUrl);
    const instance = await app.instantiate(
      {},
      {
        loadDeferredModules: async (names, loadModule) => {
          for (const name of names) {
            const response = await fetch(new URL(name, baseUrl).href + version);
            if (!response.ok) {
              throw new Error(`Failed to load live demo chunk ${name} (${response.status})`);
            }
            // Hand the loader bytes rather than a Response: the generated
            // loader calls compileStreaming for Response sources, which fails
            // under a non-wasm MIME. ArrayBuffer routes through WebAssembly.compile.
            await loadModule(name, await response.arrayBuffer());
          }
        },
      },
    );
    instance.invokeMain();
    const api = window.artisanalLiveDemos;
    if (!api) {
      throw new Error('Live demo dispatcher did not expose artisanalLiveDemos.');
    }
    return {api};
  })();
  runtimePromises.set(basePath, promise);
  promise.catch(() => {
    if (runtimePromises.get(basePath) === promise) {
      runtimePromises.delete(basePath);
    }
  });
  return promise;
}

export type LiveExampleProps = {
  /** Stable id from examples.json's `browser.entryId`. */
  demoId: string;
  title?: string;
  caption?: string;
  height?: number;
};

type Status = 'idle' | 'loading' | 'ready' | 'error';

/**
 * Lazily loads the deferred Dart dispatcher and hosts one demo in a sized,
 * focus-gated card. Visibility only gates the initial load; once mounted the
 * session stays alive so scrolling away and back preserves demo state. Hover
 * or keyboard focus warms the card before it reaches the viewport center.
 */
export default function LiveExample({
  demoId,
  title,
  caption = 'Click the demo to focus. Keys are captured only while it has focus.',
  height = 480,
}: LiveExampleProps): React.JSX.Element {
  const baseUrl = useBaseUrl('/live-demos/');
  const basePath = baseUrl.endsWith('/') ? baseUrl : `${baseUrl}/`;
  const reactId = useId();
  const containerId = `live-demo-${reactId.replace(/[^a-zA-Z0-9_-]/g, '')}`;
  const cardRef = useRef<HTMLElement | null>(null);
  const hostRef = useRef<HTMLDivElement | null>(null);
  const handleRef = useRef<LiveDemoHandle | null>(null);
  const sessionRef = useRef(0);
  const [inView, setInView] = useState(false);
  const [attempt, setAttempt] = useState(0);
  const [status, setStatus] = useState<Status>('idle');
  const [error, setError] = useState<string | null>(null);
  const [focused, setFocused] = useState(false);
  const [isFullscreen, setIsFullscreen] = useState(false);

  useEffect(() => {
    const onChange = () => setIsFullscreen(document.fullscreenElement === cardRef.current);
    document.addEventListener('fullscreenchange', onChange);
    return () => document.removeEventListener('fullscreenchange', onChange);
  }, []);

  const toggleFullscreen = useCallback(
    (event: React.MouseEvent<HTMLButtonElement>) => {
      event.stopPropagation();
      if (document.fullscreenElement) {
        void document.exitFullscreen();
      } else {
        void cardRef.current?.requestFullscreen()?.catch(() => {});
      }
    },
    [],
  );

  // Only the initial visibility matters; once warmed, scrolling away must not
  // stop the session. Hover/focus also arm the load before scroll-center.
  const warm = useCallback(() => setInView(true), []);

  useEffect(() => {
    const target = cardRef.current;
    if (!target) return;
    if (typeof IntersectionObserver === 'undefined') {
      setInView(true);
      return;
    }
    const observer = new IntersectionObserver(
      (entries) => {
        if (entries.some((entry) => entry.isIntersecting)) {
          setInView(true);
          observer.disconnect();
        }
      },
      {rootMargin: '120px 0px', threshold: 0.01},
    );
    observer.observe(target);
    return () => observer.disconnect();
  }, []);

  useEffect(() => {
    if (!inView) return;
    const host = hostRef.current;
    if (!host) return;
    const session = ++sessionRef.current;
    let cancelled = false;
    let handle: LiveDemoHandle | null = null;
    setStatus('loading');
    setError(null);
    setFocused(false);

    const onReady = () => {
      if (cancelled || session !== sessionRef.current) return;
      setStatus('ready');
    };
    const onFocusIn = () => setFocused(true);
    const onFocusOut = () => setFocused(false);
    host.addEventListener('artisanal-ready', onReady);
    host.addEventListener('focusin', onFocusIn);
    host.addEventListener('focusout', onFocusOut);

    void (async () => {
      try {
        const runtime = await loadRuntime(basePath);
        if (cancelled) return;
        await runtime.api.load(demoId);
        if (cancelled) return;
        const started = await runtime.api.start(demoId, containerId);
        if (cancelled) {
          started.stop();
          return;
        }
        handle = started;
        handleRef.current = started;
        if (started.isReady()) {
          onReady();
        } else {
          started.ready().then(onReady, (err: unknown) => {
            if (cancelled) return;
            setStatus('error');
            setError(err instanceof Error ? err.message : String(err));
          });
        }
      } catch (err) {
        if (cancelled) return;
        setStatus('error');
        setError(err instanceof Error ? err.message : String(err));
      }
    })();

    return () => {
      cancelled = true;
      host.removeEventListener('artisanal-ready', onReady);
      host.removeEventListener('focusin', onFocusIn);
      host.removeEventListener('focusout', onFocusOut);
      if (handle) handle.stop();
      if (handleRef.current === handle) handleRef.current = null;
    };
  }, [inView, attempt, basePath, demoId, containerId]);

  const focusDemo = useCallback(() => {
    handleRef.current?.focus();
  }, []);

  const retry = useCallback(
    (event: React.MouseEvent<HTMLButtonElement>) => {
      event.stopPropagation();
      runtimePromises.delete(basePath);
      setStatus('loading');
      setError(null);
      setAttempt((value) => value + 1);
    },
    [basePath],
  );

  const label = title ?? `Live demo: ${demoId}`;
  return (
    <figure
      className={styles.card}
      ref={cardRef}
      aria-label={label}
      data-live-demo={demoId}
      data-live-demo-state={status}
      onMouseEnter={warm}
      onFocus={warm}
    >
      <div
        className={styles.stage}
        style={{height}}
        onClick={focusDemo}
        onKeyDown={(event) => {
          if (event.key === 'Escape') handleRef.current?.blur();
        }}
      >
        <div id={containerId} ref={hostRef} className={styles.host} />
        {status !== 'ready' && (
          <div
            className={`${styles.overlay} ${status === 'error' ? styles.error : ''}`}
            role={status === 'error' ? 'alert' : 'status'}
          >
            {status === 'error' ? (
              <>
                <span>Live demo failed to load: {error ?? 'unknown error'}</span>
                <button
                  type="button"
                  className={styles.retryButton}
                  onClick={retry}
                >
                  Retry
                </button>
              </>
            ) : (
              'Loading live demo…'
            )}
          </div>
        )}
        {status === 'ready' && (
          <>
            <button
              type="button"
              className={styles.expandButton}
              onClick={toggleFullscreen}
              aria-label={isFullscreen ? 'Exit fullscreen' : 'Expand demo fullscreen'}
              title={isFullscreen ? 'Exit fullscreen' : 'Expand demo fullscreen'}
            >
              {isFullscreen ? '✕' : '⛶'}
            </button>
            <div className={styles.focusBadge} aria-hidden="true">
              {focused ? 'Focused · keys captured' : 'Click to focus'}
            </div>
          </>
        )}
      </div>
      <figcaption className={styles.caption}>{caption}</figcaption>
    </figure>
  );
}
