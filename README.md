# Priki 💗

A cozy space for two, built for couples who want to feel a little closer even when they're miles apart.

Priki is a mobile-first couples app prototype focused on small, meaningful interactions: daily conversations, love notes, shared memories, important dates, and little reminders of affection. It is built with **React Native**, **Expo**, **Expo Router**, and **TypeScript**.

> **Project status:** Frontend prototype with a Supabase client, encrypted native auth-session persistence, and an initial email/password authentication layer. Authentication UI, profile/relationship resolution, partner pairing, cloud synchronization, and production feature-data integration are not complete yet. Most feature screens still use mock/demo data and in-memory React Context state.

---

## Features

### 🏡 Home
- A shared home screen for the couple.
- Relationship context and important date highlights.
- Quick access to the app's core spaces.
- Mood/profile presentation components.

### 💬 Daily Us
- A curated bank of daily conversation prompts.
- Write and submit an answer to the daily question.
- Reveal the couple's answers when both are submitted.
- React to a partner's answer.
- Skip and revisit the current question.
- Browse previous daily entries in history.

Daily question selection is based on a **shared couple timezone**. Both partners should see the same question for the same couple-day, even if their device timezones differ. The prototype currently uses a demo couple configuration.

### 💌 Love Notes
- Compose notes for your partner.
- Save notes as drafts.
- Schedule a note for a future date (prototype UI/state).
- Edit notes and cancel scheduled notes.
- Mark notes as favorites or react with a heart.
- Track note states such as draft, sent, delivered, and opened in the demo experience.

### 📸 Memories
- Create memories with a title, description, date, and image reference.
- Browse the couple's memory collection.
- Open a memory to view its details.
- Edit and delete memories created by the current demo user.

### 🫶 Little Affection
- Send small affection activities to your partner.
- View the affection activity list.
- Keep a personal collection of reasons you love your partner.
- Add, favorite, delete, and randomly pick a reason from the reasons jar.

### 🗓️ Dates & Milestones
- Maintain important relationship dates.
- Set the relationship start date.
- Add, edit, and remove custom dates.
- Manage a planned meeting date.
- Add and manage manual milestones.

### 🔔 Notifications
- View notification items for app activity.
- Mark one notification or all notifications as read.
- Clear the notification list.
- Unread count is reflected in the app UI.

### 👤 Profile & Settings
- View and edit the demo couple profile.
- Manage notification preferences.
- Configure couple settings, including the shared timezone used by Daily Us.

---

## Tech Stack

| Technology | Usage |
| --- | --- |
| [React Native](https://reactnative.dev/) | Cross-platform mobile UI |
| [Expo SDK 58](https://docs.expo.dev/versions/v58.0.0/) | App development and native tooling |
| [Expo Router](https://docs.expo.dev/router/introduction/) | File-based navigation |
| [TypeScript](https://www.typescriptlang.org/) | Type-safe application code |
| [React Context](https://react.dev/reference/react/useContext) | Feature-level state management |
| [React Native Reanimated](https://docs.swmansion.com/react-native-reanimated/) | Animations |
| [React Native Gesture Handler](https://docs.swmansion.com/react-native-gesture-handler/) | Gesture interactions |
| [Expo Vector Icons](https://icons.expo.fyi/) | Iconography |
| [Supabase JS](https://supabase.com/docs/reference/javascript/introduction) | Supabase client and Auth foundation |
| [Expo SQLite](https://docs.expo.dev/versions/v58.0.0/sdk/sqlite/) | Local application persistence |
| [Expo SecureStore](https://docs.expo.dev/versions/v58.0.0/sdk/securestore/) | Device-protected Supabase session encryption key |
| [AsyncStorage](https://react-native-async-storage.github.io/async-storage/) | Encrypted session payload persistence |
| [Noble Ciphers](https://github.com/paulmillr/noble-ciphers) | AES-256-GCM authenticated session encryption |

The repository includes a **Bun lockfile** (`bun.lock`), so Bun is the preferred package manager for this project.

---

## Getting Started

### Prerequisites

Install the following:
- [Bun](https://bun.sh/) (recommended, to use the committed lockfile)
- [Node.js](https://nodejs.org/) (required by the JavaScript tooling)
- [Expo Go](https://expo.dev/go) for device testing, or an Android emulator / iOS simulator

### 1. Clone the repository

```bash
git clone https://github.com/prithvikings/priki.git
cd priki
```

### 2. Install dependencies

```bash
bun install
```

### 3. Configure Supabase

Copy `.env.example` to `.env` and set the Project URL and Publishable key from your Supabase dashboard:

```bash
cp .env.example .env
```

```dotenv
EXPO_PUBLIC_SUPABASE_URL=https://your-project-ref.supabase.co
EXPO_PUBLIC_SUPABASE_PUBLISHABLE_KEY=your-supabase-publishable-key
```

The publishable key is safe to include in a client app when Row Level Security and least-privilege database policies are correctly configured. Never put a Supabase `service_role` key in an Expo `EXPO_PUBLIC_` variable or in the mobile app.

### 4. Start the development server

```bash
bun run start
```

Then use the Expo CLI prompts to open the app on a connected device or simulator.

You can also start a target directly:

```bash
bun run android
bun run ios
bun run web
```

> **Note:** Expo Go only supports the native modules included in the Expo Go client. If a future dependency requires custom native code, create and use an Expo development build.

---

## Available Scripts

| Command | Description |
| --- | --- |
| `bun run start` | Start the Expo development server |
| `bun run android` | Start the app on an Android emulator/device |
| `bun run ios` | Start the app on an iOS simulator/device |
| `bun run web` | Start the web version |
| `bun run lint` | Run Expo's ESLint checks |
| `bun run reset-project` | Run the repository's Expo starter reset script |

Additional validation commands:

```bash
bunx tsc --noEmit
bunx expo-doctor
```

---

## Project Structure

The app uses Expo Router. Files inside `src/app/` define routes and layouts; reusable UI and feature logic live outside the route directory.

```text
.
├── assets/
│   └── images/                 # App icon, splash screen, and image assets
├── src/
│   ├── app/
│   │   ├── _layout.tsx         # Root stack and global providers
│   │   └── (tabs)/
│   │       ├── _layout.tsx     # Main tab navigation
│   │       ├── index.tsx       # Home
│   │       ├── daily-us/       # Daily question and answer history
│   │       ├── notes/          # Love Notes and note composer
│   │       ├── memories/       # Memory list, details, create and edit
│   │       ├── affection/      # Affection activities and reasons jar
│   │       ├── dates/          # Important dates and meeting details
│   │       ├── milestone/      # Milestone screens
│   │       ├── notifications.tsx
│   │       ├── profile.tsx
│   │       └── settings.tsx
│   ├── components/             # Shared UI components
│   ├── data/                   # Demo couple data
│   ├── features/
│   │   ├── affection/          # Affection and reasons state, types, mock data
│   │   ├── daily-us/           # Question bank, date logic, answers, history
│   │   ├── dates-profile/      # Profile, settings, dates and milestones
│   │   ├── memories/            # Memory models, provider and mock data
│   │   ├── notes/               # Love note models, provider and mock data
│   │   └── notifications/      # Notification state and actions
│   └── theme/                  # Colors, typography, spacing and shadows
├── app.json                    # Expo app configuration
├── package.json
├── bun.lock
└── tsconfig.json
```

### Authentication foundation

The current auth layer is exposed through `AuthProvider` and the `useAuth()` hook. It supports:
- Email/password registration with a display name stored as Supabase user metadata.
- Email/password sign-in.
- Local-device sign-out.
- Session restoration and auth-state updates.
- A loading status and a separate session-initialization error.
- User-facing messages for common credential, verification, password, rate-limit, and connectivity errors.

Example usage from a component inside the root provider:

```tsx
const { user, status, signUp, signIn, signOut } = useAuth();
```

Registration passes `display_name` in user metadata. The existing database trigger creates the corresponding `public.profiles` row; the client must not insert a second profile. When email confirmation is enabled in Supabase, registration may return without a session and `requiresEmailConfirmation` will be true.

The authentication screen is available at `/auth` and supports email/password sign-in and registration. If email confirmation is enabled in Supabase, the screen explains that the user must verify their email before signing in.

### Identity and relationship resolution

The authenticated user is resolved to the database-created profile through `useIdentity()`. After the profile is ready, `RelationshipProvider` resolves the user's current relationship through the existing `couple_members` and `couples` tables.

The `useRelationship()` hook exposes:
- `loading` while authentication/profile/relationship resolution is in progress.
- `paired` with the active couple and its active member IDs.
- `unpaired` when there is no active couple and no archived relationship history.
- `archived` when there is no active couple but archived relationship history exists.
- `error` when profile or relationship resolution fails.
- `history` on the resolution result, retaining prior memberships for historical context.
- `refreshRelationship()` to explicitly reload relationship state after a pairing action.

Relationship resolution is read-only. It never creates a couple, accepts an invitation, or changes membership. Those actions must be explicit user-initiated operations through the existing database RPCs. A user with ended membership history but no archived couple is reported as unpaired while their history remains available.

### Architecture Notes
- **Routes:** Expo Router maps files in `src/app/` to screens and nested layouts.
- **Shared UI:** Reusable components such as headers, avatars, buttons, cards, and screen containers are in `src/components/`.
- **Feature modules:** Each feature groups its provider, components, types, utilities, and demo data under `src/features/<feature>/`.
- **State:** Feature providers expose state and actions through React Context hooks, such as `useDailyUs()`, `useNotes()`, and `useMemories()`.
- **Theme:** Centralized design tokens are exported from `src/theme/`.

---

## Current Prototype Limitations

The current repository is primarily a client-side prototype. Keep these limitations in mind when evaluating or extending it:
- **Backend integration is incomplete:** Authentication is connected to Supabase, but feature repositories are not yet connected to Supabase.
- **Pairing actions are not implemented yet:** Authentication screens, profile resolution, relationship resolution, and route protection are in place. An authenticated user without an active couple is routed to the onboarding screen. Couple creation and invitation acceptance remain a subsequent implementation step; onboarding does not create a couple automatically.
- **In-memory state:** Feature providers use React state. User-created or edited data is not persisted to a database and may reset when the app reloads.
- **Simulated partner activity:** Some partner responses and activities are demo interactions, not live communication with another device.
- **No guaranteed push delivery:** The notification feature currently manages an in-app mock notification list; it is not a configured push-notification service.
- **Scheduled notes are prototype state:** Scheduling is represented in the client-side feature model and does not imply background delivery.
- **Media handling is not cloud storage:** Memory images and note attachments are represented through local/image references; no upload service is configured.

A production release will need a secure shared data layer, authentication, couple invitation/pairing, persistence, authorization rules, media storage, and real-time or notification infrastructure.

---

## Development Guidelines
- Keep route components inside `src/app/`.
- Put reusable components in `src/components/` and feature-specific logic in `src/features/`.
- Use Expo Router for navigation.
- Keep design tokens in `src/theme/` instead of scattering colors and spacing values.
- Use Expo-compatible package versions. Prefer `bunx expo install <package>` when adding Expo or React Native dependencies.
- Run lint and TypeScript checks before submitting changes.

---

## Contributing

Contributions and improvements are welcome.
1. Fork the repository.
2. Create a feature branch.
3. Make focused changes and test on the relevant platform.
4. Run the available lint and type-check commands.
5. Open a pull request with a clear summary and screenshots for UI changes.

---

## License

This project is distributed under the license in the [LICENSE](./LICENSE) file.