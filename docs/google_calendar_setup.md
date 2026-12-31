# Setting up Google Calendar sign-in

What this gets you: the "Connect Google Calendar" button on the [add-calendar page](https://thehomemakershaven.com/calendar_sources/new). The button only appears when both `GOOGLE_CLIENT_ID` and `GOOGLE_CLIENT_SECRET` are set (`config/initializers/calendar_sign_in.rb`).

These are the same two keys that Sign in with Google uses. If Sign in with Google already works, the button is already showing, and what is left is steps 2, 3, 5 and 9: turn the Calendar API on, add the calendar scope, add the calendar redirect URIs to the existing client, and get the app verified. Do not create a second OAuth client; the app reads one pair of keys for both.

These steps come from Google's documented process, not from a run-through against your account, so some console labels may differ slightly.

## Values the app expects

| Thing | Value |
| --- | --- |
| Production redirect URI (calendar) | `https://thehomemakershaven.com/users/auth/google_calendar/callback` |
| Local redirect URI (calendar) | `http://localhost:3000/users/auth/google_calendar/callback` |
| Production redirect URI (Sign in with Google) | `https://thehomemakershaven.com/users/auth/google_oauth2/callback` |
| Local redirect URI (Sign in with Google) | `http://localhost:3000/users/auth/google_oauth2/callback` |
| User type | External |
| Scopes | `openid`, `.../auth/userinfo.email`, `.../auth/userinfo.profile`, `https://www.googleapis.com/auth/calendar.events.readonly` |
| API to enable | Google Calendar API |
| Env vars | `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET` |

The production host is taken from the `APP_HOST` default in `config/environments/production.rb`. If the live site is served from `www.` or another host, use that instead. The redirect URI must match exactly, including scheme and no trailing slash.

`calendar.events.readonly` is what Google calls a sensitive scope. That is why step 9 exists: until Google has verified the app, people see a "Google hasn't verified this app" warning before the consent screen.

## 1. Open the Google Cloud project

- [ ] Open the [Google Cloud console](https://console.cloud.google.com/) and pick the project that holds the Sign in with Google client, using the project menu at the top.
- [ ] If there is no project yet, create one from that menu ([direct link](https://console.cloud.google.com/projectcreate)). Name it `HomemakersHaven`. Projects and OAuth clients cost nothing.

Everything below happens inside that one project.

## 2. Turn on the Google Calendar API

- [ ] Open the [Google Calendar API page](https://console.cloud.google.com/apis/library/calendar-json.googleapis.com) in the API Library.
- [ ] Check the project name at the top is the right one, then click **Enable**.

This step is easy to miss because sign-in works without it. With the API off, people can connect their calendar but every sync fails with the "usually temporary" message.

## 3. Set up the consent screen

These pages are under [Google Auth Platform](https://console.cloud.google.com/auth/overview) in the console. On a new project the Overview page shows **Get started** and asks for the first few of these in a short wizard.

**Branding** ([link](https://console.cloud.google.com/auth/branding))

- [ ] **App name:** `HomemakersHaven`. Users see this on the consent screen.
- [ ] **User support email** and **Developer contact email:** addresses you read. Google sends verification questions to the developer contact.
- [ ] **App logo**, **Application home page** (`https://thehomemakershaven.com`), **Privacy policy link** (`https://thehomemakershaven.com/privacy`) and **Terms of service link** (`https://thehomemakershaven.com/terms`).
- [ ] **Authorized domains:** `thehomemakershaven.com`.

**Audience** ([link](https://console.cloud.google.com/auth/audience))

- [ ] **User type:** External. Internal only allows accounts in your own Google Workspace organisation.
- [ ] While **Publishing status** is "Testing", add your own Google accounts under **Test users**. Only test users can connect in that state.

**Data Access** ([link](https://console.cloud.google.com/auth/scopes))

- [ ] Click **Add or remove scopes**.
- [ ] Tick `openid`, `.../auth/userinfo.email` and `.../auth/userinfo.profile` if they are not already there.
- [ ] Find `https://www.googleapis.com/auth/calendar.events.readonly` (filter by "Google Calendar API"; it only shows after step 2) and tick it. It will be listed under "Your sensitive scopes".
- [ ] Click **Update**, then **Save**.

Add only that calendar scope. The app does not ask for any other, and each extra sensitive scope has to be justified in verification.

## 4. Create the OAuth client

Skip this step if the Sign in with Google client already exists.

- [ ] Go to **Clients** ([link](https://console.cloud.google.com/auth/clients)) → **Create client**.
- [ ] **Application type:** Web application. **Name:** `HomemakersHaven web` (only you see this).
- [ ] Leave **Authorized JavaScript origins** empty.
- [ ] Under **Authorized redirect URIs**, add all four URIs from the table at the top.
- [ ] Click **Create**.
- [ ] Copy **Client ID**. This is `GOOGLE_CLIENT_ID`.
- [ ] Copy **Client secret** straight away with its copy button, or download the JSON. For newly created clients Google shows the secret only at this point. This is `GOOGLE_CLIENT_SECRET`.

Google client secrets do not expire. If the secret is lost, open the client from the [Clients page](https://console.cloud.google.com/auth/clients), add a new secret there, switch the env vars over, then disable and delete the old one.

## 5. Add the calendar redirect URIs to an existing client

Skip this step if you did step 4.

- [ ] Go to **Clients** ([link](https://console.cloud.google.com/auth/clients)) and open the existing web client.
- [ ] Under **Authorized redirect URIs**, click **Add URI** and enter `https://thehomemakershaven.com/users/auth/google_calendar/callback`.
- [ ] Add `http://localhost:3000/users/auth/google_calendar/callback` the same way.
- [ ] Leave the two `google_oauth2` URIs in place. Sign in with Google needs them.
- [ ] Click **Save**. Google says changes can take a few minutes to a few hours to apply.

## 6. Set the keys

Skip this step if Sign in with Google already works in that environment; the keys are the same ones.

**Locally**

- [ ] Add both lines to `.env`:
  ```
  GOOGLE_CLIENT_ID=<client id, ends in .apps.googleusercontent.com>
  GOOGLE_CLIENT_SECRET=<client secret>
  ```
- [ ] Restart the Rails server and Sidekiq. The keys are read at boot.

**Production (Railway)**

- [ ] Open the project in the [Railway dashboard](https://railway.com/dashboard), go to the web service's **Variables** tab, and add both variables.
- [ ] Add the same two variables to the Sidekiq worker service. The worker is what refreshes tokens during sync, so it needs them even if the web service has had them for a while.
- [ ] Paste from the console's copy button, not from terminal output, so no stray characters come along.
- [ ] Redeploy both services.

## 7. Test it

Use a Google account that is on the test users list on the [Audience page](https://console.cloud.google.com/auth/audience).

- [ ] Go to [Calendars → Add calendar](https://thehomemakershaven.com/calendar_sources/new) ([local](http://localhost:3000/calendar_sources/new)). The "Connect Google Calendar" button should show.
- [ ] Connect the account. Google shows the consent screen with a tick box for "View events on all your calendars". Leave it ticked. You should land back on the calendar with "… connected", and events should appear within a moment.
- [ ] On the [calendar page](https://thehomemakershaven.com/calendar) ([local](http://localhost:3000/calendar)), open the Google calendar's settings and use **Sign in again**. It should reconnect the same calendar, not add a second one.
- [ ] Start a connect from [Calendars → Add calendar](https://thehomemakershaven.com/calendar_sources/new) ([local](http://localhost:3000/calendar_sources/new)) and untick the calendar box before pressing Continue. You should return to the add page with the "wasn't connected" message.
- [ ] Start a connect and press Cancel on Google's page. Same result.
- [ ] Repeat the connect from the iOS or Android app.
- [ ] Sign out and use Sign in with Google on the [sign-in page](https://thehomemakershaven.com/users/sign_in) ([local](http://localhost:3000/users/sign_in)), to check the redirect URI changes did not disturb it.

To test the "permission is gone" path, remove the app's access at [myaccount.google.com/connections](https://myaccount.google.com/connections), then run a sync from the [calendar page](https://thehomemakershaven.com/calendar). The calendar should show the "sign in again" message.

## 8. Know what "Testing" status does

While the publishing status on the [Audience page](https://console.cloud.google.com/auth/audience) is "Testing":

- Only accounts on the [test users list](https://console.cloud.google.com/auth/audience) can connect. Everyone else gets "Access blocked" with `Error 403: access_denied`.
- The permission to read a calendar lasts 7 days. After that the calendar stops syncing and shows the "sign in again" message. This is Google's rule for apps in testing, not a bug in the app.

So "Testing" is fine for trying things out, but nobody's calendar stays connected for more than a week in it.

## 9. Publish and get verified

- [ ] On the [Audience page](https://console.cloud.google.com/auth/audience), click **Publish app**. The status changes to "In production".

From that point any Google account can connect and the 7-day limit no longer applies. Until verification is done, though, people see "Google hasn't verified this app" and have to click **Advanced** → **Go to HomemakersHaven (unsafe)** to carry on, and Google caps the app at 100 such users in total. Sign in with Google is not affected, because it only asks for email and profile.

To remove the warning and the cap:

- [ ] Add and verify `thehomemakershaven.com` in [Google Search Console](https://search.google.com/search-console), signed in as an owner or editor of the Cloud project. Google checks that the authorized domain belongs to you this way.
- [ ] Make sure the [home page](https://thehomemakershaven.com) links to the [privacy policy](https://thehomemakershaven.com/privacy), and that the privacy policy says what the app does with calendar data. It already covers that it stores the account's email and reads the calendar's events.
- [ ] Record a short screen video showing the whole connect flow: clicking "Connect Google Calendar", Google's consent screen with the address bar visible (the reviewer looks for the client ID in it), and the events showing in the app afterwards. Upload it to [YouTube](https://studio.youtube.com) as unlisted.
- [ ] Open the [Verification Center](https://console.cloud.google.com/auth/verification) and start the submission. For the scope justification, say that the app shows the household's events alongside its meals and chores, only reads events and never changes them, and that `calendar.events.readonly` is the narrowest scope that allows this. Paste the video link.
- [ ] Watch the inbox of the developer contact address set on the [Branding page](https://console.cloud.google.com/auth/branding). Reviewers reply by email and the submission stalls until they are answered.

Verification for a sensitive scope usually takes from a few days to a few weeks. It does not need the paid security assessment; that is only for restricted scopes such as full Gmail or Drive access.

If the [branding](https://console.cloud.google.com/auth/branding), [scopes](https://console.cloud.google.com/auth/scopes) or authorized domains change later, Google may ask for verification again.

Some Google Workspace organisations block third-party apps regardless of verification. Those users can still add their calendar with an ICS link.

## Troubleshooting

| What you see | Likely cause |
| --- | --- |
| No Google button on the add page | One of the two env vars is missing in `.env` or in [Railway](https://railway.com/dashboard), or the server was not restarted |
| `Error 400: redirect_uri_mismatch` | The `google_calendar` URI is missing from the client on the [Clients page](https://console.cloud.google.com/auth/clients) (step 4 or 5), or differs from the site's real host, scheme or path. Recent changes can also take a while to apply |
| `Error 401: invalid_client` | Wrong client ID or secret, or the client was deleted. Compare with the [Clients page](https://console.cloud.google.com/auth/clients) |
| "Access blocked", `Error 403: access_denied` | Publishing status is "Testing" and the account is not a test user. Both are on the [Audience page](https://console.cloud.google.com/auth/audience) |
| "Google hasn't verified this app" | Normal until step 9 is finished. Progress shows in the [Verification Center](https://console.cloud.google.com/auth/verification) |
| "Access blocked: … can only be used within its organization" | User type is Internal; it should be External. Change it on the [Audience page](https://console.cloud.google.com/auth/audience) |
| Returns to the [add page](https://thehomemakershaven.com/calendar_sources/new) with "wasn't connected" | The person unticked the calendar box or pressed Cancel |
| Connected, but syncs fail with the "usually temporary" message | The [Calendar API](https://console.cloud.google.com/apis/library/calendar-json.googleapis.com) is not enabled (step 2), or the worker service in [Railway](https://railway.com/dashboard) is missing the env vars. The log line starting `[CalendarAccount]` has Google's reason |
| Every Google calendar asks to "sign in again" after about a week | Publishing status on the [Audience page](https://console.cloud.google.com/auth/audience) is still "Testing" (step 8) |
| One calendar asks to "sign in again" | The person removed access at [myaccount.google.com/connections](https://myaccount.google.com/connections), changed their password, or has not synced for six months |

## Reference

- [Using OAuth 2.0 for web server applications](https://developers.google.com/identity/protocols/oauth2/web-server)
- [Manage OAuth clients](https://support.google.com/cloud/answer/15549257) and [app audience](https://support.google.com/cloud/answer/15549945)
- [Sensitive scope verification](https://developers.google.com/identity/protocols/oauth2/production-readiness/sensitive-scope-verification)
- [Unverified apps](https://support.google.com/cloud/answer/7454865) (the warning screen and the 100-user cap)
- [Refresh token expiration](https://developers.google.com/identity/protocols/oauth2#expiration)
- [Events: list](https://developers.google.com/workspace/calendar/api/v3/reference/events/list) (what `CalendarAccount::Google` calls)
- Code: `config/initializers/calendar_sign_in.rb`, `config/initializers/devise.rb`, `app/models/calendar_account/google.rb`, `app/models/calendar_grant.rb`
