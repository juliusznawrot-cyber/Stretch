# Stretch

Stretched resolution for games on a MacBook, with no black bars. One switch, three levels.

![Stretch](screenshot.png)

| Level | Resolution |
| --- | --- |
| Mniej (less) | 1600 × 1080 |
| Średnio (medium) | 1440 × 1080 |
| Więcej (more) | 1280 × 1080 |

The app is in Polish.

## Install

1. Download `Stretch.zip` from [Releases](../../releases/latest) and unzip it.
2. Move `Stretch.app` to Applications and open it.
3. macOS will block it the first time, because the app is not signed with a paid Apple developer account. Go to System Settings → Privacy & Security, scroll down and click **Open Anyway**. Only do this if you trust the source. You can also read the code and build it yourself.
4. Turn the switch on. macOS asks for Screen Recording permission. Allow **Stretch**, then click **Już włączone** and the app reopens.

## Use

1. Close the game.
2. Turn the switch on, or press **Control + Option + R**.
3. Click **Zostaw** to keep the picture. If you do nothing, it goes back to normal after 15 seconds.
4. Start the game.

The same shortcut turns it off. Quitting the app always restores the normal picture.

## Good to know

- Needs macOS 14 or newer and a MacBook. Tested only on a MacBook Air M4 with macOS 26.
- The game runs on a hidden virtual display and the app draws it stretched over the built-in screen. That is why it needs Screen Recording. Nothing is saved or sent anywhere, and the app never connects to the internet.
- This can add a little input delay and uses some extra GPU power.
- It uses a private macOS feature (`CGVirtualDisplay`), so a future macOS update could break it.

## Build

```sh
./build.sh
```
