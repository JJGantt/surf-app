# Working in surf-app

## Two surfaces, one feed — they change together

The phone shows the hub's `/surf` page; the watch draws `/api/surf/live` natively. Both read the same
payload, so a change to what that payload MEANS — a new field, a blended value replacing two, a label
that moves — is one change across both, in the same commit. Shipping it to one surface first is how they drift.

The same rule reaches the hub: the payload is built in status-hub `server/routes/surf.js` (`surfLive`), so a
field added there is added to `SurfCore/Sources/SurfCore/Live.swift` and drawn in both places, or it is not
added yet. `Live` declares only what the watch draws, because a declared field that goes missing makes the whole
feed unreadable.

## Rules live in SurfCore, views do not have any

`SurfCore/` is a Swift package with everything that decides something: the feed, which read wins, the crown and
the swipe, the complication's timeline, the phone page's recovery and the failure log. It imports no UI, so
`cd SurfCore && swift test` runs it on any Mac in seconds, and CI (`.github/workflows/tests.yml`) on every push.
A control's rule goes there with a test that presses it while the network never answers.

## Failures

Every failure goes to the hub's `POST /api/surf/log` (`FailureLog`), which reports it to the ops responder. Lines
wait on disk until the hub has them. **That route is public**, since this app has no credential and a public repo
can hold none, so it takes an event name from the hub's list and numbers, never text: a new `log.add("…")` needs its
sentence in status-hub `server/lib/surflog.js` `EVENTS`, or it arrives as an unlisted failure.

Every line carries a `CrashReport` (`SurfCore/CrashReport.swift`, **a copy**: it is edited in the health repo, whose
`responder/README.md` § Crash reports says what it holds and what the watch cannot report): the chain of errors, the
file and line, and the last steps before it. A new control or request adds a `CrashReport.step("name")`. All three
processes start it at launch, which is how a crash, a hang or a kill of the phone app, the watch app or the
complication arrives. `tools/testflight.sh` and the workflow keep each build's symbols before uploading it, and
upload nothing if they could not.

- The feed, on the watch and in the complication: no answer, a refusal, a body that does not decode, or one with no
  days (sent as `feed-failed` with status 200: the hub has no forecast), which keeps the last good readings. No
  connection at all is sent as a warning, which is counted and not raised.
- The phone's page: a load that failed (`PageLoader` tries again after 5 s, doubling to 5 minutes, and at once when
  the app or the network comes back), a web process iOS ended (loaded again at once if the page was up, but with
  those same waits when it ends again within 5 minutes or before it is up), and a script error on it, with its kind
  and its stack as lines and columns.

## Everything is computed by the hub

Colours, labels, compass points, where a rating sits on its scale (`rating_rank`). The apps lay values out and never derive one — the
same rule status-hub works by, and for the same reason: two surfaces that each do their own arithmetic
end up disagreeing about the same number.

## The watch is the day around the screen's edge, and it does not scroll

The band follows the SCREEN'S OWN rounded-square border (`EdgeDial`), not a circle inscribed in it —
a circle wastes the corners and stops short of the bezel.

ITS CORNER RADIUS IS A GUESS AND CAN ONLY BE JUDGED ON THE DEVICE. There is no way to ask for the
screen's: the simulator's framebuffer is a flat rectangle with no mask, and `ContainerRelativeShape`
resolves to a plain SQUARE-CORNERED rectangle in an app's root — measured by drawing it and reading
the pixels back, not assumed. So the only test is the wrist: too large a radius and the band cuts the
corner, pulling away from the bezel diagonally while still hugging it along the straights. It is not a clock either: the whole way
round is 6am to 6pm, 6am at the bottom, up the left, noon at the top, down the right to 6pm, because
that is the day worth surfing. The hub sends every day of the forecast (`days` in `surfLive`), each
one those twelve hours, plus that day's water at local noon for the grid pane's plot. Outside in: the RATING band, the wave HEIGHT band, then two numbers an hour — the height that breaks, to a
decimal, and the wind, bare because its colour is its direction.

THE INNER BAND IS WAVE HEIGHT, on the heat map's own blue, the same measure as the grid pane's second band: the
two panes must not mean different things by one blue. Rain has a pane of its own.
The exact height earns its place because Surfline's range is coarse: a whole morning reads `1-2 ft`
while the raw numbers climb 1.5, 1.6, 1.5 through it. Swell PERIOD is not drawn per hour — it moves a
median of one second across a daylight day here, and 10-12s and 12-20s hours rate the same, so twelve
of them would be one number written twelve times.

IT IS A CLOCK FACE. TWELVE SLOTS, NEVER ANOTHER NUMBER — an hour is a twelfth of the ring and sits
where a clock puts it: 6 at the BOTTOM, 9 at the LEFT, 12 at the TOP, 3 at the RIGHT. It is worn on a
wrist beside a watch face, and any other count makes a position stop meaning a time. 6am and 6pm
SHARE the bottom, exactly as they do on a clock, and that shared point is the day's boundary — which
is why it lands on the vertical with nothing contrived to put it there. An hour owns the block from
its own mark to the next, so the twelfth runs 5pm to 6pm and the ring covers 6am to 6pm while only
6am through 5pm carry marks.

THE BOUNDARY IS A GAP, cut from the END of the day rather than centred on the mark: 6am begins exactly
at bottom centre, because the clock position is the point of the ring, so the missing arc sits to the
RIGHT of it, taken out of the last hour's tail. Ten points of arc, converted from the border's own
perimeter so it is the same gap on any size of watch.

SQUARE WHERE THE DAY BEGINS, ROUNDED WHERE IT ENDS. 6am starts hard against bottom centre, so that
edge is butt-capped; the far side of the gap is the only place the band simply stops, and a rounded
end there reads as a deliberate gap rather than a band that has been cut off. Only the LAST stroke is
capped — its own leading round cap is hidden under the stroke before it.

THE SEAM-KILLING OVERRUN MUST NOT SPILL INTO IT. Strokes overrun each other by a hair because abutting
strokes on fractional pixels antialias into pale seams — and left unclamped the last stroke paints
over the boundary, showing a ten-point gap as a hairline. It is clamped to the gap's own edge.

Flanking it, a SUNRISE clockwise and a SUNSET anticlockwise — the two sides of
the day in the one vocabulary that needs no key. Neither symbol sits ON the boundary and neither can:
6am is where the day starts, so the first hour's own figures and the join are the same point. They go
in the clear arc either side instead. The line stops outside the numbers, because drawn through them
it is a strikethrough on a figure.

EACH HOUR'S NUMBERS SIT AT ITS OWN MARK, the leading edge of its block, which is where the spoke
stands at that hour — so the reading, its block and the clock hand all agree. Centring the block on
the mark instead puts the last half hour of the day before the first half hour of it, and leaves no
edge at the bottom to call a boundary.

THE BAND IS ONE CONTINUOUS RIBBON, not twelve tiles. The colour holds flat across the middle of each
hour and crosses to the next over a fade centred on the join, so a morning that improves reads as a
sweep. Drawn as 144 short strokes with an interpolated colour rather than a gradient, because Canvas
will not run a gradient along an arbitrary path — and each stroke overruns the next by a hair, since
abutting strokes on fractional pixels antialias into exactly the pale seams the fade exists to
remove. The day's own boundary never fades: that edge stays hard.

THE NOW-BAR STOPS AT 0.84 of the radius. The sea, swell and water lines reach about 0.78 at the
sides, so a longer one strikes through them — at 3pm it lands across the water temperature.

THREE PANES THAT PAN, and the GRID is the middle one and the default — the week is the question the
app is opened with, and the other two hang off it: the day's own detail LEFT, the rain RIGHT. All
three are laid out side by side in a row that is offset to bring one into view, so a swipe drags the
next in from the edge rather than swapping it in place. Clipped to `paneW`, which is the width of the
CLEAR MIDDLE — the ring's hourly figures sit about 45 points in from each edge and a wider pane paints
over them as it slides past.

THE RAIN PANE is seven columns, not ten: the rain forecast is shorter than the surf one, and padding
it to match would say the week ends in drought rather than that nothing is known. It draws ALL 24 HOURS where the surf grid draws only the twelve worth surfing: rain before dawn or at
ten at night still decides something. Under each column is that day's HIGHEST chance across the whole
day — the number anyone actually asks of a rain forecast, and higher than a daylight-only reading
whenever the weather comes overnight —
and under that the air HIGH over its LOW, unlabelled and without units, because on a column already
headed by its day and footed by a percentage, a bigger number over a smaller one in the seventies
reads as nothing else.

The air figures are taken over the WHOLE local day (`air_hi` / `air_lo`, computed in `surfLive` from
the snapshot's `aT`), not over the drawn hours: the day's low is a pre-dawn number, and reading it off
6am onward reports the morning's low as the day's.

TWO GESTURES, TWO INDEPENDENT THINGS. The CROWN picks the DAY — today out to the end of the forecast
— and the ring redraws for it. A horizontal SWIPE picks what the MIDDLE says, and nothing else:
the live readings, or every day at once as a grid. Either pane works on any day, because the two
never touch. A swipe rather than a `TabView`: the crown is already bound to this view and watchOS's
paging styles want it for themselves.

IT OPENS ON TODAY, always. Late in the evening that is a ring whose twelve hours have all been and
gone, and it is still the day to open on — the crown is one turn away from tomorrow, and a face that
quietly shows a different day than the one asked for is worse than one showing a finished day
honestly.

WHERE NOW IS COMES FROM THE HUB (`now_hour`), not the device: `Calendar.current` on the watch is the
PHONE's timezone, so a spoke placed locally lands on the wrong hour the moment the phone travels.

THE CROWN'S SPEED IS ITS RANGE. Bound straight to the day index, ten days is the crown's whole travel
and a flick lands three days from the one you wanted; `perDay` gives each day four detents. The day
label carries its DATE as well as its weekday (`FRI 9/25`), because Friday comes round twice in ten
days and the span crosses a month. A long press hides the edge numbers for the bands alone; a tap goes back to
today at once and reads the feed again behind it, never changing the pane, which stays where the user put it.

THE RING IS DIMMED UNTIL WHAT IT SHOWS HAS JUST BEEN READ: while a read is under way, which is how a tap shows
it was taken, and after one that failed, with a small `wifi.exclamationmark` under the pane. The last readings
stay up either way. The newest read wins: an older answer or failure landing late changes nothing, and the jump to
today happens on the press, never when the answer lands, which would take the crown away from a day picked
meanwhile. All of it is `Glance` in SurfCore.

THE GESTURES' RESOLUTION ORDER IS LOAD-BEARING. A plain `.onTapGesture` beside `.onLongPressGesture`
loses most FIRST taps: the long press claims the touch and waits out its duration before anything else
is asked. They are an `ExclusiveGesture` with the tap first, and the drag is SIMULTANEOUS rather than
in that chain, because a gesture that must fail before a tap is considered delays every tap by its own
threshold. The crown's own green accessory is hidden (`digitalCrownAccessory(.hidden)`) — it is a
scroll position and there is nothing here to scroll.

THE GRID PANE is the hub's own heat map turned to fit a square screen — a day per COLUMN, an hour per
row, the rating band over the height band on the same blue, and the water across the same columns.

EARLY AT THE BOTTOM, LATE AT THE TOP: 6am the bottom row, 5pm the top. That is the ring's own
orientation, since 6 o'clock is the bottom of a clock, and the hub's heat map's (`y = base + GRID_H -
h * ch` in cards/surf.js). Running it the other way makes the two panes of one screen disagree about
which end of the day is which, which is exactly how it reads as upside down.

ONE CONTINUOUS FIELD OF COLOUR. Cells touch; the only gaps are the two that carry meaning — before
each SUNDAY so a week is countable, and between the rating band and the height band. A gap everywhere is a grid
ruled in black. Each column is headed by its weekday letter, the crown's day in full white.

THE WATER'S RANGE IS WRITTEN IN THE BLANK at the right, high and low. The marine model stops a few
days short of the surf forecast, so the last columns carry no line — and a line with no scale beside
it says only that the water changed, not to what.

THE CROWN'S DAY IS A WHITE LINE DOWN ITS COLUMN, through both bands and the water, with its letter in white. It
is the only thing tying this pane to the crown, since the ring is out behind the numbers at the edge.

`days` is ONE array and it is both the ring and the grid, so the two cannot disagree about a day.

The middle is the measured wind and the sea, and the wind's direction is an ARROW pointing where it
BLOWS (`dir_to` in the feed) — a compass point has to be turned around in your head first. There is
no unit and no gust beside it: the big figure on a surf face is knots, and the arrow and the reading's
age stack next to it instead. The age shows only when the hub says `stale`, which it judges against
the reporting station's cadence — the dock reports every six minutes and the KNRB fallback hourly, so
one threshold would flag a current hourly report through most of every hour of an outage. The water
temperature reads at the same size as the sea and swell lines and in its own colour (`water_color`,
cold blue to warm orange, computed by `waterColor` in the hub and spread across the 51-88F Mayport
itself runs rather than a generic wetsuit chart's range); the `/surf` page's Water card draws the
same number the same way. Nothing but the bands touches the edge, because
text under them is unreadable on both.

THE MODEL RIDES AS A GHOST BEHIND THE MEASUREMENT, and only when the two genuinely disagree. The hub
decides that (`diverged` in `lib/livewind.js`) on the HALF-HOUR AVERAGE, so a gust cannot raise it and
a divergence that has not held is not one; it qualifies on 4 kt of speed, 40 degrees of direction, or
a sector disagreement at any size, each of which is above this spot's own noise. The watch then draws
a dim arrow at the direction the model expected and its speed under the live figure.

It says WHICH WAY and BY HOW MUCH the forecast is wrong, which an indicator light cannot. And it ADDS
rather than replaces: in agreement the ghost is simply absent.

THE MIDDLE IS LIVE WHATEVER DAY THE RING IS, which is why NO SPOKE ACROSS ANY HOUR is what says the
ring has rolled over to tomorrow, and nothing writes it in words. A label is the wrong instrument for
it wherever it is put: placed anywhere near the middle it is read as qualifying the measured wind and
sea, which are never tomorrow's, and the top of the screen is under the bands and across the noon
numbers. A clock hand pointing at no hour already says these are not the hours you are in.

Water Lock is Apple's, not ours: an app can stop its own touches but not watchOS's gestures, so a
half-measure inside the app is worse than the real thing (it costs double tap; Apple support 108413).

Check it in the simulator rather than guessing, which takes about a minute:

    xcrun simctl boot <watch udid>            # xcrun simctl list devices available | grep Watch
    xcodebuild -project Gnarcast.xcodeproj -scheme GnarcastWatch -destination "id=<udid>" \
      -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
    xcrun simctl install <udid> build/Build/Products/Debug-watchsimulator/GnarcastWatch.app
    xcrun simctl launch <udid> com.jaredgantt.surf.watchkitapp
    xcrun simctl io <udid> screenshot /tmp/watch.png

## The watch widgets — one extension, two different things

`WatchWidgets/` ships both, and they are NOT the same API with different shapes:

- A **CONTROL** (`ControlWidget`, watchOS 26+) reaches Control Center, the Smart Stack and an Ultra's
  Action button — three surfaces for one declaration. It is drawn by the SYSTEM from a `Label`: a
  symbol and some text, and there is no way to put a gauge, a colour or a reading of ours in it. So
  the control opens the app and does nothing else. The two kinds that exist are a BUTTON and a TOGGLE;
  nothing else. A control cannot hold stored properties either, since the system instantiates it.

  **ITS INTENT IS AN `OpenIntent` AND LIVES IN `Shared/`.** Both halves are load-bearing and each
  fails the same silent way — a control that draws perfectly and does nothing at all when tapped.
  A plain `AppIntent` with `openAppWhenRun` is not enough: a launching control takes an `OpenIntent`,
  which opens a TARGET, so the target enum exists even with one case. And the intent has to compile
  into the WATCH APP as well as the extension, because the system launches the app and runs
  `perform()` there — `Shared/` is in both targets, which is why it lives there rather than beside
  the widget. status-hub's `WatchWidgets/RecordIntent.swift` is the same pattern, added to its app
  target by path for the same reason.
- A **COMPLICATION** (`Widget` + `StaticConfiguration`) is a view of OURS on the watch face, so this
  is where a reading goes: the rating as colour with the height inside it, in the same grammar as the
  app's own ring. Four families — circular, corner, rectangular, inline.

ONE READ COVERS THE REST OF THE DAY (`FaceTimeline`, SurfCore): an entry an hour, so the face turns to the
right hour between refreshes. A refresh that fails keeps what the last good one drew, for six hours, and asks
again in 30 minutes.

THE COMPLICATION REFRESHES HOURLY, and that is a budget rather than a preference: watchOS grants a
complication a small number of background refreshes a day and refuses the rest, so asking every few
minutes leaves the face STALER than asking hourly. The forecast moves on a six-hour capture anyway.

THE EXTENSION NEEDS ITS OWN ASSET CATALOG, and this is not optional decoration. A widget extension
resolves its accent colour from ITS OWN bundle, not the containing app's — Apple's template ships an
`Assets.xcassets` with `AccentColor` and `WidgetBackground` for exactly that reason. Built without
one, the extension carries no `Assets.car` at all, and a control's symbol can resolve to a tint that
cannot be painted: the icon is not missing, it is invisible. `ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME`
has to name it too, or the catalog ships and nothing points at it.

`com.jaredgantt.surf.watchkitapp.widgets` must be registered before archiving — an unregistered bundle id fails the
archive with a missing-profile error that names the profile rather than the id.

## Builds

`tools/testflight.sh` from this Mac, first. `.github/workflows/testflight.yml` is the backup for when
the Mac is away. Both number builds by UTC time; see README.

TestFlight has a DAILY UPLOAD CAP — about 21 builds in a rolling day here, and the refusal is
`Upload limit reached. The upload limit for your application has been reached.` Verify layout in the
simulator and batch changes into one upload rather than shipping a build per adjustment.

`tools/devinstall.sh` installs straight onto the phone over USB, no TestFlight. It picks the connected
iPhone itself (skipping old pairings devicectl still lists as `unavailable`) and builds for that
device with `-allowProvisioningDeviceRegistration`, so a replacement handset, which is a new UDID
however identical it looks, is registered in the developer account by the build. Three things have to
be true once per device and each fails silently in its own way:

- **The WATCH is registered in the developer account.** The build registers only its destination, the
  phone. An unregistered watch is refused by every profile, and the error names the profile, not the
  device, so it reads as a signing problem.
- **Developer Mode is on**, on the phone AND on the watch, and the iOS device support files for its
  OS version are downloaded (Xcode offers this on first connect; they run to gigabytes).
- **THE BUILD NUMBER MUST EXCEED WHAT TESTFLIGHT LAST PUT ON THE WATCH.** `project.yml` carries
  `CURRENT_PROJECT_VERSION: "1"`, so a plain `xcodebuild` produces build 1; the watch app is then a
  downgrade from the TestFlight copy and watchOS refuses it WITHOUT AN ERROR — the Watch app's install
  spinner goes all the way round and the app never appears. The script stamps the same UTC timestamp
  testflight.sh does, which keeps the two paths monotonic.

A dev-signed build registers a SANDBOX APNs token, so it cannot receive push from the hub. It does not
matter for Gnarcast, which sends none; it would silently break StatusHub.
