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

type DartWasmModule = {
  compileStreaming: (source: Promise<Response>) => Promise<{
    instantiate: (
      imports: Record<string, unknown>,
      options: {
        loadDeferredModules: (
          names: string[],
          loadModule: (name: string, source: Response | ArrayBuffer) => Promise<void>,
        ) => Promise<void>;
      },
    ) => Promise<{invokeMain: (...args: unknown[]) => void}>;
  }>;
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

async function loadRuntime(basePath: string): Promise<LiveRuntime> {
  const existing = runtimePromises.get(basePath);
  if (existing) return existing;
  const promise = (async () => {
    if (typeof WebAssembly === 'undefined' || !('compileStreaming' in WebAssembly)) {
      throw new Error('This browser does not support WebAssembly streaming compilation.');
    }
    const baseUrl = new URL(basePath, window.location.href);
    const loaderUrl = new URL('live-demos.mjs', baseUrl).href;
    const wasmUrl = new URL('live-demos.wasm', baseUrl).href;
    const module = (await import(/* webpackIgnore: true */ loaderUrl)) as DartWasmModule;
    const app = await module.compileStreaming(fetch(wasmUrl));
    const instance = await app.instantiate(
      {},
      {
        loadDeferredModules: async (names, loadModule) => {
          for (const name of names) {
            const response = await fetch(new URL(name, baseUrl).href);
            if (!response.ok) {
              throw new Error(`Failed to load live demo chunk ${name} (${response.status})`);
            }
            await loadModule(name, response);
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
  promise.catch(() => runtimePromises.delete(basePath));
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
 * focus-gated card. Off-screen cards stop their browser host and restart fresh
 * when they scroll back into view.
 */
export default function LiveExample({
  demoId,
  title,
  caption = 'Click the demo to focus. Keys are captured only while it has focus.',
  height = 300,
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
  const [status, setStatus] = useState<Status>('idle');
  const [error, setError] = useState<string | null>(null);
  const [focused, setFocused] = useState(false);

  useEffect(() => {
    const target = cardRef.current;
    if (!target) return;
    if (typeof IntersectionObserver === 'undefined') {
      setInView(true);
      return;
    }
    const observer = new IntersectionObserver(
      (entries) => {
        const entry = entries[entries.length - 1];
        if (entry) setInView(entry.isIntersecting);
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
  }, [inView, basePath, demoId, containerId]);

  const focusDemo = useCallback(() => {
    handleRef.current?.focus();
  }, []);

  const label = title ?? `Live demo: ${demoId}`;
  return (
    <figure
      className={styles.card}
      ref={cardRef}
      aria-label={label}
      data-live-demo={demoId}
      data-live-demo-state={status}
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
            {status === 'error'
              ? `Live demo failed to load: ${error ?? 'unknown error'}`
              : 'Loading live demo…'}
          </div>
        )}
        {status === 'ready' && (
          <div className={styles.focusBadge} aria-hidden="true">
            {focused ? 'Focused · keys captured' : 'Click to focus'}
          </div>
        )}
      </div>
      <figcaption className={styles.caption}>{caption}</figcaption>
    </figure>
  );
}
