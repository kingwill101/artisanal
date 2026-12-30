import 'dart:js_interop';

import 'package:artisanal_widgets/app.dart' show WidgetApp, runWidgetApp;
import 'package:github_cli/src/app/dashboard.dart';
import 'package:github_cli/src/app/pull_request_view.dart';
import 'package:github_cli/src/client/client_http.dart';
import 'package:github_cli/src/utils/pull_request_input.dart';
import 'package:web/web.dart' as web;

const _defaultRepo = 'dart-lang/sdk';
const _tokenStorageKey = 'github_cli_token';

void main() async {
  final rawSearch = web.window.location.search;
  final query = Uri.tryParse(rawSearch.isNotEmpty ? rawSearch : '?')
      ?.queryParameters;
  final repo = (query?['repo'] ?? '').trim();
  final prNumber = (query?['pr'] ?? '').trim();

  // Token resolution: explicit ?token= wins (and is remembered in
  // localStorage), then the stored token, then an interactive prompt.
  // A GitHub device-flow OAuth handshake cannot run from the browser
  // (the device/code endpoint sends no CORS headers and this demo has
  // no registered OAuth client), so a fine-grained PAT pasted once is
  // the supported web sign-in.
  var token = (query?['token'] ?? '').trim();
  if (token.isNotEmpty) {
    web.window.localStorage.setItem(_tokenStorageKey, token);
  } else {
    token = (web.window.localStorage.getItem(_tokenStorageKey) ?? '').trim();
  }
  if (token.isEmpty) {
    _showTokenPrompt();
    return;
  }

  final effectiveRepo = repo.isNotEmpty ? repo : _defaultRepo;
  final client = GithubHttpClient(token: token);

  if (prNumber.isNotEmpty) {
    final number = int.tryParse(prNumber);
    if (number == null || number < 1) {
      _showError('Invalid PR number: "$prNumber". Must be a positive integer.');
      return;
    }
    await runWidgetApp(
      WidgetApp(
        GithubPullRequestView(
          client: client,
          target: GithubPullRequestTarget(
            repository: effectiveRepo,
            number: number,
          ),
        ),
      ),
    );
  } else {
    await runWidgetApp(
      WidgetApp(
        GithubCliDashboard(
          client: client,
          repository: effectiveRepo,
          limit: 20,
        ),
      ),
    );
  }
}

void _showTokenPrompt() {
  final container = web.document.createElement('div') as web.HTMLDivElement;
  container.style.fontFamily = 'monospace';
  container.style.padding = '20px';
  container.style.color = '#e6e6e6';

  final heading = web.document.createElement('div') as web.HTMLDivElement;
  heading.textContent = 'GitHub CLI demo — sign in';
  heading.style.fontSize = '18px';
  heading.style.marginBottom = '8px';

  final instructions = web.document.createElement('div') as web.HTMLDivElement;
  instructions.textContent =
      'Paste a fine-grained personal access token with read access (and '
      'write access for mutations). It is stored only in this browser\'s '
      'localStorage and sent directly to api.github.com. Alternatively '
      'open this page with ?token=ghp_... in the URL.';
  instructions.style.marginBottom = '12px';
  instructions.style.maxWidth = '560px';

  final form = web.document.createElement('form') as web.HTMLFormElement;
  final input = web.document.createElement('input') as web.HTMLInputElement;
  input.type = 'password';
  input.placeholder = 'ghp_... or github_pat_...';
  input.autocomplete = 'off';
  input.style.width = '360px';
  input.style.marginRight = '8px';
  final button = web.document.createElement('button') as web.HTMLButtonElement;
  button.textContent = 'Sign in';
  button.type = 'submit';
  form.appendChild(input);
  form.appendChild(button);

  final hint = web.document.createElement('div') as web.HTMLDivElement;
  hint.style.marginTop = '8px';
  hint.style.color = '#f08a80';

  form.addEventListener(
    'submit',
    (web.Event event) {
      event.preventDefault();
      final value = input.value.trim();
      if (value.isEmpty) {
        hint.textContent = 'Paste a token first.';
        return;
      }
      web.window.localStorage.setItem(_tokenStorageKey, value);
      web.window.location.href = web.window.location.href;
    }.toJS,
  );

  container.appendChild(heading);
  container.appendChild(instructions);
  container.appendChild(form);
  container.appendChild(hint);
  web.document.body!.appendChild(container);
  input.focus();
}

void _showError(String message) {
  final canvas = web.document.createElement('div') as web.HTMLDivElement;
  canvas.style.color = 'red';
  canvas.style.fontFamily = 'monospace';
  canvas.style.padding = '20px';
  canvas.textContent = message;
  web.document.body!.appendChild(canvas);
}
