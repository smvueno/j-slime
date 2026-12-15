<p align="center">
  <img src="docs/media/logo.png" alt="J-SLIME" width="200">
</p>

<h1 align="center">J-SLIME</h1>

<p align="center">A tiny black slime pet that lives on top of the macOS Dock.<br>
  <a href="https://smvueno.github.io/j-slime/"><strong>smvueno.github.io/j-slime</strong></a></p>

<p align="center">
  <img src="docs/media/hero.gif" alt="J-SLIME dancing on top of the Dock, shimmying, then pumping a fist on the beat" width="560">
</p>

<p align="center">
  <a href="https://ko-fi.com/jensmadsen"><img src="https://ko-fi.com/img/githubbutton_sm.svg" alt="Support me on Ko-fi"></a>
</p>

J-SLIME is a small, soft, slightly curious blob who sits on your Dock and keeps you company while you work. He stays out of the way, and he is nice to have around.

Put on some music and he dances to it. He hears whatever your Mac is playing, from a music app to a video in the browser, and picks his moves bar by bar: a sway for a quiet intro, hops and fist pumps when the beat drops. The sound never leaves your Mac.

## What he does

- Sits on top of the Dock and looks around.
- Squishes like real goo. He is a soft body, not a canned animation.
- Can be grabbed, stretched and thrown.
- Hops back up onto the Dock when he falls off.
- Naps when he is left alone for a while.
- Dances to whatever music your Mac plays, changing moves with the song.
- Never blocks clicks, except on his own body. Over the Dock, clicks go to the Dock.

## A day with him

<table align="center">
  <tr>
    <td align="center"><img src="docs/media/sit.gif" alt="J-SLIME sitting on the Dock and looking around" width="360"><br>Sits, looks around, wiggles</td>
    <td align="center"><img src="docs/media/nap.gif" alt="J-SLIME napping on the Dock" width="360"><br>Naps when left alone</td>
  </tr>
  <tr>
    <td align="center"><img src="docs/media/throw.gif" alt="J-SLIME thrown off the Dock, then hopping back" width="360"><br>Thrown, dizzy, hops back home</td>
    <td align="center"><img src="docs/media/happy.gif" alt="J-SLIME smiling while the pointer pets him" width="360"><br>Smiles when you pet him</td>
  </tr>
  <tr>
    <td align="center"><img src="docs/media/dance.gif" alt="J-SLIME hopping on the beat, then jumping with a fist up" width="360"><br>Dances when music plays</td>
    <td align="center"><img src="docs/media/poke.gif" alt="J-SLIME hopping out of the pointer's way on the Dock" width="360"><br>Hops out of the pointer's way</td>
  </tr>
</table>

## Faces

<p align="center">
  <img src="docs/media/faces/happy.png" alt="happy" width="110">
  <img src="docs/media/faces/love.png" alt="love" width="110">
  <img src="docs/media/faces/wink.png" alt="wink" width="110">
  <img src="docs/media/faces/sleepy.png" alt="sleepy" width="110">
  <img src="docs/media/faces/surprised.png" alt="surprised" width="110">
  <img src="docs/media/faces/excited.png" alt="excited" width="110">
</p>

## Install

You need a Mac with Apple silicon (M1 or newer) and macOS 15 or newer.

1. Download `Slime.zip` from the [latest release](https://github.com/smvueno/j-slime/releases/latest).
2. Double-click `Slime.zip` to unzip it. You get a folder named `Slime` with `Slime.app` inside.
3. Drag `Slime.app` into your Applications folder.
4. Open Terminal (in Applications, then Utilities), paste this line and press Return:

   ```sh
   xattr -dr com.apple.quarantine /Applications/Slime.app
   ```

   This clears the mark macOS puts on downloaded apps. J-SLIME is not notarized by Apple, because that needs a paid Apple developer account, so without this step macOS says he is damaged and only offers the Trash. He is not damaged.
5. Open `Slime.app` from your Applications folder. macOS asks you to allow him in System Settings, Privacy & Security, Accessibility. Switch Slime on there (the app is still called Slime inside macOS). He stays hidden until you do, then appears on top of your Dock.
6. macOS then asks whether Slime may record system audio. Allow it if you want him to dance to your music. He is happy either way.

That's it. He does not ask again.

### Quit or remove him

- To quit, right-click him and choose Quit. He has no Dock icon and no menu bar icon.
- He runs only when you open him. He does not start by himself when you log in.
- To remove him, quit him and drag `Slime.app` from Applications to the Trash. His settings are in the folder `~/Library/Application Support/Slime`, which you can delete too. You can also remove him from the Accessibility and Screen & System Audio Recording lists in System Settings, Privacy & Security.

## Requirements to build him

- An Apple silicon Mac running macOS 15 or newer.
- Xcode with Swift 6.2.
- The Accessibility permission. He uses it to find where the Dock is, so he knows where to sit. He stays hidden until you allow it.
- System Audio Recording permission, asked right after he first appears. The dance listens to the system audio output only to find the beat. Each bit of audio is turned into one loudness number and thrown away. Nothing is recorded, saved or sent anywhere, and the app contains no network code.

## Build and run

```sh
scripts/make-app.sh
open build/Slime.app
```

The script builds a release binary and wraps it in `build/Slime.app`, signed with the first code-signing identity it finds on your Mac, or ad hoc if there is none. With an ad hoc signature macOS forgets the Accessibility permission on every rebuild. You can pick an identity with the `SLIME_SIGN_IDENTITY` environment variable.

Run the tests with:

```sh
swift test
```

## How it works

- The body is 48 skin points joined by springs, with water-balloon pressure, surface tension, ripple smoothing and a soft memory of his shape. Every point collides with the screen edges and the Dock.
- A Metal shader draws him as one glossy blob with a face.
- While he sits still, he plays back recorded idle clips instead of simulating the soft body, and the display link pauses when nothing changes, so he costs almost nothing.
- The physics starts only when something happens: he is grabbed, the Dock moves, or he hops.

## Status

A personal project and a work in progress. He is not sandboxed and not on the App Store.

## Made by Jens

Hi, I'm Jens, a photographer and app maker. I make small apps that are fun to use. J-SLIME is a little friend for your Dock while you work. I hope he makes you smile too 😊

If he does, you can buy me a coffee. It keeps him (and me) going!

<p align="center">
  <a href="https://ko-fi.com/jensmadsen"><img height="40" src="https://storage.ko-fi.com/cdn/kofi3.png?v=6" alt="Buy me a coffee at ko-fi.com"></a>
</p>
<p align="center">Ko-fi takes cards and PayPal, and you need no account. <a href="https://paypal.me/smvueno">PayPal directly</a> works too.</p>

## Free to use. Not free to sell.

J-SLIME is MIT + Commons Clause, Copyright (c) 2026 Jens Madsen. Free to use, change and share with credit. Selling it, or charging for hosting, installing or support, needs a deal.

| You want to | Allowed? |
|---|---|
| Use J-SLIME at home or at work | Yes, free |
| Install it on all computers in your own company | Yes, free |
| Change it and share your version for free, with credit to Jens Madsen | Yes, free |
| Sell J-SLIME or a renamed copy | Needs a deal |
| Charge people to install, set up, host or support it | Needs a deal |

**Want to sell it, bundle it or offer it as a paid service? Let's make a deal.** Email jens@harudigi.com. Good offers are welcome.

The legal text is in [LICENSE](LICENSE).

## More fun things from Jens

- [J-MOUNT](https://smvueno.github.io/j-mount/): cloud drives and servers right in Finder, from a light menu-bar app.
- [J-SOCIAL](https://smvueno.github.io/J-SOCIAL/): all your Gmail, Instagram and WhatsApp accounts in one tiny Mac app.
- [J-FRUITS](https://smvueno.github.io/j-fruits/): the fruit merge game you can throw, free in your browser.
- [See everything Jens makes](https://smvueno.github.io/)

## Contributing

Bug reports and pull requests are welcome. By contributing you agree that your contribution is licensed under the same terms as the project, and that Jens Madsen may also license it under other terms.
