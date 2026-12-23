use crate::call::now_secs;
use crate::wire::{Opt, Question, Request};

fn o(label: &str, description: &str, preview: Option<&str>) -> Opt {
    Opt { label: label.into(), description: Some(description.into()), preview: preview.map(Into::into) }
}

fn q(header: &str, question: &str, multi: bool, options: Vec<Opt>) -> Question {
    Question { question: question.into(), header: Some(header.into()), multi_select: multi.then_some(true), options }
}

fn req(sid: &str, repo: &str, title: &str, branch: &str, mins: i64, questions: Vec<Question>) -> Request {
    Request { session_id: sid.into(), cwd: std::env::var("HOME").map(|h| format!("{h}/code/{repo}")).unwrap_or_default(), transcript_path: String::new(),
              title: title.into(), branch: branch.into(), questions, deadline: now_secs() + mins * 60, hook_pid: 0 }
}

/// Three calls covering every shape the UI must handle: previews (Markdown, diff, ASCII mockup),
/// multi-select, a four-question call, a call close to its deadline.
pub fn demo_requests() -> Vec<Request> {
    vec![
        req("7f3a9c21-auth", "atlas-api", "Add SSO login to the admin console", "feat/sso-login", 58, vec![
            q("Auth method", "Which sign-in method should the admin console use for SSO?", false, vec![
                o("OIDC with PKCE (Recommended)", "Standards-based, works with Okta, Entra and Google.", Some(
"### OIDC + PKCE\n\nThe console redirects to the identity provider and exchanges a one-time code.\n\n```ts\nconst url = await oidc.authorizationUrl({\n  scope: \"openid email profile\",\n  code_challenge: pkce.challenge,\n  code_challenge_method: \"S256\",\n});\n```\n\n- No client secret in the browser\n- Refresh tokens rotate\n- **Two days** of work")),
                o("SAML 2.0", "Older enterprise standard; some customers still require it.", Some(
"### SAML 2.0\n\n| | SAML 2.0 |\n|---|---|\n| Setup per customer | metadata XML exchange |\n| Library | `samlify` |\n| Effort | ~4 days |\n\nXML signatures are a frequent source of security bugs.")),
                o("Magic links", "Email a one-time link; no IdP needed.", None),
            ]),
            q("Session store", "Where should sessions live once the user is signed in?", false, vec![
                o("Signed cookie", "Stateless; nothing to run.", Some(
"```diff\n- app.use(session({ store: new MemoryStore() }))\n+ app.use(cookieSession({\n+   name: \"atlas\",\n+   keys: [env.SESSION_KEY],\n+   maxAge: 8 * 60 * 60 * 1000,\n+ }))\n```")),
                o("Redis", "Server-side sessions you can revoke instantly.", Some(
"```\n  browser ──cookie(id)──▶ api ──GET sess:id──▶ redis\n                                   ◀── {user, exp} ──\n```\nRevoking = `DEL sess:id`.")),
            ]),
        ]),
        req("b91e04d7-ui", "pebble-web", "Redesign the onboarding flow", "design/onboarding-v2", 41, vec![
            q("Layout", "Which layout should the first onboarding screen use?", false, vec![
                o("Split hero", "Illustration left, form right.", Some(
"```\n┌──────────────────────┬──────────────────────┐\n│                      │  Create your space   │\n│      ◠‿◠  art        │  ┌────────────────┐  │\n│                      │  │ Name           │  │\n│                      │  └────────────────┘  │\n│                      │  [ Continue → ]      │\n└──────────────────────┴──────────────────────┘\n```")),
                o("Centered card", "One focused card on a soft background.", Some(
"```\n┌─────────────────────────────────────────────┐\n│                                             │\n│        ╭─────────────────────────╮          │\n│        │   Create your space     │          │\n│        │   [ Name            ]   │          │\n│        │   [ Continue →      ]   │          │\n│        ╰─────────────────────────╯          │\n└─────────────────────────────────────────────┘\n```")),
                o("Full-bleed steps", "Each step fills the screen, with a progress bar.", None),
            ]),
            q("Steps", "Which steps should onboarding include?", true, vec![
                o("Workspace name", "Required to create anything.", None),
                o("Invite teammates", "Higher activation, but adds friction.", None),
                o("Pick a template", "Gets people to a populated screen fast.", None),
                o("Connect calendar", "Only useful for the scheduling feature.", None),
            ]),
            q("Tone", "What tone should the copy take?", false, vec![
                o("Warm and plain", "Short, friendly sentences.", None),
                o("Playful", "Jokes and personality.", None),
            ]),
            q("Analytics", "Should we track each step's drop-off?", false, vec![
                o("Yes, anonymous", "Step counts only, no user ids.", None),
                o("No", "Ship without tracking.", None),
            ]),
        ]),
        req("c44d8812-db", "ledger-core", "", "fix/migration-lock", 4, vec![
            q("Migration", "The migration locks the `payments` table for ~40 s. How should we run it?", false, vec![
                o("Online with pt-osc (Recommended)", "No lock; takes longer and needs the tool on the box.", Some(
"```sql\n-- pt-online-schema-change copies rows in chunks\nALTER TABLE payments ADD COLUMN settled_at DATETIME NULL;\n```\n\nRuns ~12 min on prod, **no write lock**.")),
                o("Maintenance window", "Run it as is at 2 AM with a status page notice.", None),
            ]),
        ]),
    ]
}
