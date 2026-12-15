//! Groups open windows by similar apps. Titles are left out on purpose: shared title words
//! joined windows that were not alike.

/// What the grouping needs to know about one open window.
pub struct Window {
    /// The app's own name, as shown to the user.
    pub app: String,
    /// Its program file, such as "chrome.exe".
    pub exe: String,
}

/// Windows that look like they belong together. `members` are indexes into the given list.
#[derive(Debug, PartialEq)]
pub struct Suggestion {
    pub name: String,
    pub members: Vec<usize>,
}

/// Four windows still fit as quarters.
const MAX_WINDOWS: usize = 4;
const MAX_SUGGESTIONS: usize = 3;

/// Windows programs carry no category, so the known ones are listed here.
const KINDS: [(&str, &[&str]); 7] = [
    ("Web", &["chrome", "msedge", "firefox", "brave", "opera", "vivaldi", "arc", "zen", "librewolf", "chromium"]),
    (
        "Code",
        &[
            "windowsterminal", "powershell", "pwsh", "cmd", "code", "code - insiders", "cursor", "windsurf", "zed", "devenv", "wezterm-gui",
            "alacritty", "warp", "sublime_text", "notepad++", "idea64", "pycharm64", "webstorm64", "rider64", "clion64", "studio64", "githubdesktop",
        ],
    ),
    ("Chat", &["discord", "slack", "ms-teams", "teams", "whatsapp", "whatsapp.root", "telegram", "signal", "zoom", "messenger"]),
    ("Writing", &["winword", "notepad", "onenote", "obsidian", "notion", "wordpad"]),
    ("Design", &["photoshop", "illustrator", "indesign", "figma", "mspaint", "gimp", "inkscape", "krita", "blender", "affinity", "canva"]),
    ("Media", &["spotify", "vlc", "itunes", "applemusic", "microsoft.media.player", "wmplayer", "obs64", "mpc-hc64", "plex", "netflix"]),
    ("Money", &["quickbooks", "quicken", "qbw"]),
];

fn kind(window: &Window) -> Option<String> {
    let exe = window.exe.to_lowercase();
    let exe = exe.strip_suffix(".exe").unwrap_or(&exe);
    KINDS.iter().find(|(_, apps)| apps.contains(&exe)).map(|(name, _)| name.to_string())
}

/// `windows` come front to back, and groups keep that order. A window is in at most one
/// group. The same kind of app comes first, then several windows of one app.
pub fn suggestions(windows: &[Window]) -> Vec<Suggestion> {
    let mut free = vec![true; windows.len()];
    let mut result = Vec::new();
    let keys: [fn(&Window) -> Option<String>; 2] = [kind, |w| Some(w.app.clone())];
    for key in keys {
        for i in 0..windows.len() {
            let Some(name) = key(&windows[i]).filter(|_| free[i]) else { continue };
            if result.iter().any(|s: &Suggestion| s.name == name) {
                continue;
            }
            let same = (i..windows.len()).filter(|&j| free[j] && key(&windows[j]).as_ref() == Some(&name));
            let members: Vec<usize> = same.take(MAX_WINDOWS).collect();
            if members.len() > 1 {
                members.iter().for_each(|&m| free[m] = false);
                result.push(Suggestion { name, members });
            }
        }
    }
    result.truncate(MAX_SUGGESTIONS);
    result
}

/// "Chat: Discord, Slack", or only the app's name when the group is one app.
pub fn title(suggestion: &Suggestion, windows: &[Window]) -> String {
    let mut apps: Vec<&str> = Vec::new();
    for &i in &suggestion.members {
        if !apps.contains(&windows[i].app.as_str()) {
            apps.push(&windows[i].app);
        }
    }
    let list = apps.join(", ");
    if list == suggestion.name { list } else { format!("{}: {list}", suggestion.name) }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn check(windows: &[(&str, &str)], want: &[(&str, &[usize])]) {
        let windows: Vec<Window> = windows.iter().map(|(app, exe)| Window { app: app.to_string(), exe: exe.to_string() }).collect();
        let want: Vec<Suggestion> = want.iter().map(|(name, m)| Suggestion { name: name.to_string(), members: m.to_vec() }).collect();
        assert_eq!(suggestions(&windows), want);
    }
    const TERM: (&str, &str) = ("Terminal", "WindowsTerminal.exe");
    const BRAVE: (&str, &str) = ("Brave Browser", "brave.exe");
    const DISCORD: (&str, &str) = ("Discord", "Discord.exe");
    const SLACK: (&str, &str) = ("Slack", "slack.exe");
    const CODE: (&str, &str) = ("Visual Studio Code", "Code.exe");
    const PHOTOS: (&str, &str) = ("Photos", "Photos.exe");
    const FILES: (&str, &str) = ("Windows Explorer", "explorer.exe");

    #[test]
    fn same_kind() {
        check(&[TERM, BRAVE, DISCORD, TERM, SLACK], &[("Code", &[0, 3]), ("Chat", &[2, 4])]);
        check(&[TERM, CODE], &[("Code", &[0, 1])]);
    }
    #[test]
    fn several_windows_of_one_app() {
        check(&[FILES, PHOTOS, FILES], &[("Windows Explorer", &[0, 2])]);
    }
    #[test]
    fn nothing_alike() {
        check(&[], &[]);
        check(&[TERM, BRAVE, DISCORD, PHOTOS], &[]);
    }
    #[test]
    fn four_at_most_and_three_groups() {
        check(&[BRAVE; 6], &[("Web", &[0, 1, 2, 3]), ("Brave Browser", &[4, 5])]);
        check(
            &[TERM, TERM, BRAVE, BRAVE, SLACK, SLACK, FILES, FILES],
            &[("Code", &[0, 1]), ("Web", &[2, 3]), ("Chat", &[4, 5])],
        );
    }
    #[test]
    fn titles() {
        let w = [TERM, CODE, TERM, FILES, FILES].map(|(a, e)| Window { app: a.into(), exe: e.into() });
        let s = suggestions(&w);
        assert_eq!(title(&s[0], &w), "Code: Terminal, Visual Studio Code");
        assert_eq!(title(&s[1], &w), "Windows Explorer");
    }
}
