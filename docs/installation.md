# Installation

Start with the Dart SDK and a console project. Add the packages your app uses.

## Check your SDK

Run `dart --version`. The examples use Dart 3.13 or later in the Dart 3
series. If you need the SDK, follow the [Dart installation guide](https://dart.dev/get-dart).

## Create a project

Skip this step if you already have a Dart project.

```sh
dart create -t console dispatch
cd dispatch
```

## Add Artisanal

From the project directory, install the core package for console output,
prompts, styling and the interactive runtime.

```sh
dart pub add artisanal
```

## Add widgets

For an app built from controls such as text fields, menus and scrollable
lists, add the widget package. It runs in a terminal with the Dart SDK.

```sh
dart pub add artisanal_widgets
```

Open [Widgets](guides/widgets.md) to build a screen, or follow the
[Quick Start](quick-start.md) to run a command.
