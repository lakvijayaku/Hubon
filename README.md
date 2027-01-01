# Hubon

Rest your mouse on your MacBook's notch and it opens into a panel with the things you reach for all day. Move away and it's just the notch again.

Open the Hubon window to make it yours. The notch at the top of the window is the real one, so every change shows up as you make it.

![The Hubon window with a live notch, and settings for what each side shows and how it opens](docs/window.png)

## What's inside

- **Player:** see and control what's playing, in apps and in most browser tabs.
- **Timer and next event:** choose what shows on each side of the closed notch, or nothing at all.
- **Shelf:** drop files on the notch and drag them out later.
- **Clips:** the last few things you copied. It skips what password managers mark as private, and it can forget everything at the end of the day.
- **Actions:** pick up to seven, such as keep awake, dark mode, mute the microphone, Wi-Fi, lock screen or empty the Trash. The first one gets the big button.
- **Scenes:** open and arrange up to three apps in one click. You choose the apps, the layout, and whether a timer starts.
- **Dock previews:** hover over an open app in the Dock to see its windows live, then switch, tile or close them.
- **Commands:** press Option + N, or a shortcut you choose, and type `25` for a timer, `note buy milk`, or part of a window's name to jump to it.

![The Scenes page, with the apps placed on a small picture of the screen](docs/scenes.png)
![The Actions page at night](docs/actions.png)
![The Dock page, with an example of a preview](docs/dock.png)

The window also sets the notch's width, corners and waiting time, the order of the tools, day or night colors, and the menu bar icon.

## What you need

macOS 15 or newer. It's made for MacBooks with a notch. On other Macs, press Option + N to open it.

So far it has only been tested on one M4 MacBook Air. A second display and a Dock on the left or right side haven't been tested.

## Install the app

1. Download the `.dmg` from the [latest release](https://github.com/lakvijayaku/Hubon/releases/latest), open it, and drag the app onto Applications. Version 2.0.3 and older still have the app's first name, Notch Hub, and don't have the Hubon window. When you move up from Notch Hub, quit it and delete it first.
2. Open it. macOS will say it can't check the app, because this copy isn't notarized by Apple. Click **Done**.
3. Go to **System Settings > Privacy & Security**, scroll down, and click **Open Anyway**. You do this once per version.

If you'd rather not do that, build it yourself from the code below.

## Build it yourself

You need Xcode with Swift 6.2 or newer. You don't need a paid developer account.

1. Clone this repository and open `Hubon.xcodeproj`.
2. Press Run.

macOS links permissions to an app's signature, so it asks again after each new build. To stop that, sign with your own team as described in `Config/Signing.xcconfig`.

To run the tests, press Command + U. They use a pretend mouse, so your cursor stays put, but panels will flash on your screen.

## Permissions

Everything is optional. Hubon asks for a permission only when you turn on the part that needs it.

| Permission | What it's for |
| --- | --- |
| Accessibility | Dock previews, jumping to windows, arranging Scenes, and hiding the notch the moment you swipe to another desktop |
| Screen Recording | The pictures in Dock previews |
| Calendar | Your next event |
| Automation | Dark mode, saving to Notes, and emptying the Trash |

## Privacy

Hubon has no accounts, no analytics and no code that goes online. Window pictures are never saved.

## Good to know

Hubon steps aside in Mission Control and while you swipe between desktops, and comes back when you're done.

macOS has no public way to read what's playing, find a window on another desktop, notice Mission Control or lock the screen. Hubon uses private parts of macOS for those, so it can't be in the Mac App Store, and a macOS update could break them.

## Make it your own

This is meant as a starting point. Fork it, change anything, and share your version if you like.

1. Click **Fork** at the top of this page, then clone your fork.
2. Change `PRODUCT_BUNDLE_IDENTIFIER` to your own, such as `com.yourname.hubon`, so macOS doesn't mix up your version with this one.
3. Change something and press Run.

| Folder | What's in it |
| --- | --- |
| `Hubon/App` | Starting up, the notch's size and position, and when it opens and closes |
| `Hubon/Window` | The Hubon window: its pages, its live notch and its colors |
| `Hubon/Models` | What each part does |
| `Hubon/Views` | What each part of the notch looks like. Colors are in `Theme.swift`, animations in `Motion.swift` |
| `Hubon/DockPreviews` | The window previews above the Dock |
| `HubonTests` | The tests |

To add a tool, add a case to `HubTab` in `HubModel.swift`, give it a name and an icon, add its view to `TabContent` in `HubView.swift`, and add its settings to `ToolsPage` in `Pages.swift`.

Found a bug or made something better? Open an issue or a pull request.

## License

The code is [MIT](LICENSE). The Outfit font has its own [open license](Hubon/Fonts/Outfit%20License.txt). You can use, change, share and sell it, as long as you keep the copyright and license text.
