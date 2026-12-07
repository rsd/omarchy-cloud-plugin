//! Folio Clouds, the Folio plugin of Omarchy Cloud, on the Maintenance tab.
//! The app never writes the plugin itself: everything goes through
//! `install-folio-clouds-plugin-support.sh` (installed in ~/.local/bin by
//! install.sh), which owns the plugin's files, its folder and its checks.
//! Here: what its `status` answer means, and running it.

use std::time::Duration;

use crate::cmd::{self, Paths};
use crate::sys::{self, Output};

/// The script's file name, in ~/.local/bin.
pub const SCRIPT: &str = "install-folio-clouds-plugin-support.sh";

/// How long `status` may take (it compares a few small files).
const STATUS_LIMIT: Duration = Duration::from_secs(10);

/// The plugin's state, as the script's `status` reports it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Status {
    /// Not asked yet.
    Unchecked,
    /// `folio` is not on PATH: nothing is offered.
    FolioMissing,
    NotInstalled,
    Installed,
    /// Installed, but not what an install puts there now.
    Outdated,
    /// The script is missing, failed, or answered something else: why.
    Error(String),
}

/// The script's last line (its reason), without the "<script name>: " it
/// starts its messages with.
fn reason(out: &Output) -> String {
    let line = out.last_line();
    match line.strip_prefix(SCRIPT).and_then(|r| r.strip_prefix(": ")) {
        Some(rest) => rest.to_string(),
        None => line,
    }
}

/// The meaning of a `status` run: exactly one of its words, with the exit
/// code it documents (installed 0, outdated 3, not-installed 4,
/// folio-missing 5); anything else is an error. Exit 1 with no word is the
/// script's "cannot tell" (a plugin folder it did not leave, or its files
/// missing): its reason, as it is. Any other answer: what it exited with,
/// and its last line.
pub fn parse_status(out: &Output) -> Status {
    match (out.stdout.trim(), out.code) {
        ("installed", Some(0)) => Status::Installed,
        ("outdated", Some(3)) => Status::Outdated,
        ("not-installed", Some(4)) => Status::NotInstalled,
        ("folio-missing", Some(5)) => Status::FolioMissing,
        (word, code) => {
            let why = reason(out);
            Status::Error(match code {
                None if why.is_empty() => format!("{SCRIPT} could not run"),
                None => why,
                Some(1) if word.is_empty() && !why.is_empty() => why,
                Some(c) if why.is_empty() => format!("{SCRIPT} status exited {c}"),
                Some(c) => format!("{SCRIPT} status exited {c}: {why}"),
            })
        }
    }
}

/// Asks the script. A script that is not installed is said so, with the fix.
pub fn status(paths: &Paths) -> Status {
    let script = paths.folio_script();
    if !script.is_file() {
        return Status::Error(format!(
            "{} is missing: run install.sh",
            paths.tilde(&script)
        ));
    }
    parse_status(&sys::run_for(
        &cmd::folio_cmd(paths, "status"),
        STATUS_LIMIT,
    ))
}

/// Runs `install` or `uninstall`: Ok, or Err with the script's reason.
pub fn run(paths: &Paths, sub: &str) -> Result<(), String> {
    let o = sys::run(&cmd::folio_cmd(paths, sub));
    if o.ok() {
        return Ok(());
    }
    let why = reason(&o);
    Err(if why.is_empty() {
        format!("{SCRIPT} {sub} failed")
    } else {
        why
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn out(code: Option<i32>, stdout: &str, stderr: &str) -> Output {
        Output {
            code,
            stdout: stdout.into(),
            stderr: stderr.into(),
        }
    }

    #[test]
    fn status_words_and_codes() {
        assert_eq!(
            parse_status(&out(Some(0), "installed\n", "")),
            Status::Installed
        );
        assert_eq!(
            parse_status(&out(Some(3), "outdated\n", "")),
            Status::Outdated
        );
        assert_eq!(
            parse_status(&out(Some(4), "not-installed\n", "")),
            Status::NotInstalled
        );
        assert_eq!(
            parse_status(&out(Some(5), "folio-missing\n", "")),
            Status::FolioMissing
        );
    }

    #[test]
    fn status_anything_else_is_an_error() {
        // A word with another code, or a code with another word: never trusted.
        for (code, word) in [
            (Some(0), "outdated"),
            (Some(3), "installed"),
            (Some(4), "installed"),
            (Some(0), "Installed"),
            (Some(0), "installed extra"),
            (Some(0), ""),
            (Some(1), "installed"),
        ] {
            assert!(
                matches!(parse_status(&out(code, word, "")), Status::Error(_)),
                "{code:?} {word}"
            );
        }
        // Exit 1, no word: the script's reason alone, its name taken off.
        assert_eq!(
            parse_status(&out(
                Some(1),
                "",
                &format!(
                    "{SCRIPT}: /d/folio/plugins/cloud is a symlink, not left by {SCRIPT}; remove it yourself, then install Folio Clouds\n"
                )
            )),
            Status::Error(format!(
                "/d/folio/plugins/cloud is a symlink, not left by {SCRIPT}; remove it yourself, then install Folio Clouds"
            ))
        );
        // Another name is kept; another code says what it exited with.
        assert_eq!(
            parse_status(&out(Some(1), "", "x.sh: the plugin's files are missing\n")),
            Status::Error("x.sh: the plugin's files are missing".into())
        );
        assert_eq!(
            parse_status(&out(Some(2), "", &format!("{SCRIPT}: odd\n"))),
            Status::Error(format!("{SCRIPT} status exited 2: odd"))
        );
        assert_eq!(
            parse_status(&out(Some(1), "installed", "why")),
            Status::Error(format!("{SCRIPT} status exited 1: why"))
        );
        assert_eq!(
            parse_status(&out(Some(64), "", "")),
            Status::Error(format!("{SCRIPT} status exited 64"))
        );
        assert_eq!(
            parse_status(&out(None, "", "/x/y.sh: No such file or directory")),
            Status::Error("/x/y.sh: No such file or directory".into())
        );
        assert_eq!(
            parse_status(&out(None, "", "")),
            Status::Error(format!("{SCRIPT} could not run"))
        );
    }

    #[test]
    fn a_missing_script_is_said_with_the_fix() {
        let p = Paths::new(std::path::PathBuf::from("/nonexistent-home"));
        assert_eq!(
            status(&p),
            Status::Error(format!("~/.local/bin/{SCRIPT} is missing: run install.sh"))
        );
    }
}
