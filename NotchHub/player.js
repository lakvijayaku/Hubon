// Runs in macOS's own script tool and prints one line of JSON each time the playing media changes.
// It reads the same system service as Control Center's Now Playing. Nothing is saved or sent anywhere.
ObjC.import('Foundation');
ObjC.bindFunction('getppid', ['int', []]);

function run() {
  const out = $.NSFileHandle.fileHandleWithStandardOutput;
  const print = (value) => out.writeData($(JSON.stringify(value) + '\n').dataUsingEncoding($.NSUTF8StringEncoding));
  const type = (name) => $.NSClassFromString(name);
  const get = (read, fallback) => { try { const v = read(); return v === undefined || v === null ? fallback : v; } catch (e) { return fallback; } };
  const text = (read) => { const v = get(() => ObjC.unwrap(read()), ''); return typeof v === 'string' ? v : ''; };
  const number = (read) => { const v = Number(get(read, 0)); return isFinite(v) && v > 0 ? v : 0; };

  $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
  let controller;
  try {
    const setup = type('MRNowPlayingControllerConfiguration').alloc.initWithDestination(type('MRDestination').localDestination);
    setup.requestPlaybackQueue = true;
    setup.requestPlaybackState = true;
    setup.requestSupportedCommands = true;
    const queue = type('MRPlaybackQueueRequest').defaultPlaybackQueueRequest;
    queue.artworkWidth = 400;
    queue.artworkHeight = 400;
    setup.playbackQueueRequest = queue;
    controller = type('MRNowPlayingController').alloc.initWithConfiguration(setup);
    controller.beginLoadingUpdates;
  } catch (e) {
    print({ unavailable: true });
    return;
  }

  const parent = $.getppid();
  let last = '', lastArt = '', expected = 0, seenAt = 0, lastTitle = '', commands = [], bytes = 0, checks = 0;

  // Starts fresh about once an hour, so memory can't build up. Notch Hub restarts it right away.
  for (let round = 0; round < 9000; round++) {
    $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(0.4));
    if ($.getppid() !== parent) return;     // Notch Hub quit

    const response = get(() => controller.response, null);
    const item = get(() => response.playbackQueue.contentItems.count > 0 ? response.playbackQueue.contentItems.objectAtIndex(0) : null, null);
    const title = item ? text(() => item.metadata.title) : '';
    if (!item || !title) {
      if (last !== 'none') { last = 'none'; lastArt = ''; print({ none: true }); }
      continue;
    }

    const client = get(() => response.playerPath.client, null);
    const state = get(() => response.playbackState, 0), rate = get(() => response.playbackRate, 0);
    // The cover and the controls rarely change, so look at them often only when something new starts.
    if (title !== lastTitle) { lastTitle = title; checks = 0; }
    if (checks < 6 || checks % 6 === 0) {
      bytes = get(() => item.artwork.imageData.length, 0);
      commands = [];
      const list = get(() => response.supportedCommands, null), count = get(() => list.count, 0);
      for (let i = 0; i < count; i++) {
        const info = list.objectAtIndex(i);
        if (get(() => info.isEnabled, get(() => info.enabled, true))) commands.push(get(() => info.command, -1));
      }
      commands.sort((a, b) => a - b);
    }
    checks++;
    const media = {
      // Web pages play in a helper process, so the parent is the app you know.
      app: text(() => client.parentApplicationBundleIdentifier) || text(() => client.bundleIdentifier),
      title: title,
      artist: text(() => item.metadata.trackArtistName),
      album: text(() => item.metadata.albumName),
      duration: number(() => item.metadata.duration),
      playing: state === 1 || (state === 0 && rate > 0),
      rate: rate > 0 ? rate : 1,
      commands: commands
    };
    const end = media.duration || Infinity, position = Math.min(end, number(() => item.metadata.calculatedPlaybackPosition)), now = Date.now() / 1000;
    const drift = Math.abs(position - Math.min(end, expected + (media.playing ? (now - seenAt) * media.rate : 0)));

    const artKey = bytes > 0 ? title + media.artist + bytes : '';
    const key = JSON.stringify(media) + artKey;
    if (key === last && drift < 1.2) continue;      // nothing new, and nobody skipped ahead
    last = key;
    expected = position;
    seenAt = now;
    media.position = position;
    if (artKey !== lastArt) {
      lastArt = artKey;
      media.art = bytes > 0 ? text(() => item.artwork.imageData.base64EncodedStringWithOptions(0)) : '';
    }
    print(media);
  }
}
