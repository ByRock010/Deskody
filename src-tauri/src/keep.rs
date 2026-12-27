//! "Always play this here": turn the current music into the rule of the current application.
use crate::{
    engine::{self, Decision},
    model::*,
};

/// Settings in which `music` belongs to the application in `context`, and that rule's ID.
///
/// Reuses the application's own play rule. A rule shared by several applications, or one
/// for a site, title or file type, stays as the user wrote it.
pub fn rule_for(
    settings: &Settings,
    context: &Context,
    music: &MusicItem,
) -> Result<(Settings, String)> {
    if context.app.trim().is_empty() {
        return Err(err(
            "Kullandığın uygulama algılanamadı. Uygulamaya geçip tekrar dene.",
        ));
    }
    let mut next = settings.clone();
    let action = Action::Play {
        playlist: Some(crate::config::media_uri(&music.url)?),
        track_label: Some(music.label()).filter(|label| !label.is_empty()),
    };
    let here = |rule: &Rule| {
        matches!(rule.action, Action::Play { .. })
            && matches!(rule.matcher, Matcher::App(_) | Matcher::Apps(_))
            && engine::matches(&rule.matcher, context)
    };
    let own = next
        .rules
        .iter()
        .enumerate()
        .filter(|(_, rule)| {
            here(rule) && !matches!(&rule.matcher, Matcher::Apps(apps) if apps.len() > 1)
        })
        .max_by_key(|(_, rule)| (rule.enabled, rule.priority))
        .map(|(index, _)| index);
    let id = match own {
        Some(index) => next.rules[index].id.clone(),
        None => {
            let id = uuid::Uuid::new_v4().to_string();
            let name = context.app.trim().to_owned();
            next.rules.push(Rule {
                id: id.clone(),
                name: name.clone(),
                enabled: true,
                priority: 50,
                matcher: Matcher::Apps(vec![InstalledApplication {
                    id: Some(context.app_id.trim())
                        .filter(|id| !id.is_empty())
                        .unwrap_or(&name)
                        .to_owned(),
                    name,
                    aliases: vec![],
                }]),
                action: action.clone(),
            });
            id
        }
    };
    // Another play rule for this application must not win over the user's newest choice.
    let above = next
        .rules
        .iter()
        .filter(|rule| rule.id != id && rule.enabled && here(rule))
        .map(|rule| rule.priority + 1)
        .max()
        .unwrap_or(0)
        .min(999);
    if let Some(rule) = next.rules.iter_mut().find(|rule| rule.id == id) {
        rule.enabled = true;
        rule.action = action;
        rule.priority = rule.priority.max(above);
    }
    crate::config::validate(&next)?;
    // A pause rule or a more specific one may still decide here. Say so instead of
    // saving a rule that would do nothing.
    match engine::evaluate_rules(&next, context) {
        Decision::Play { rule_id, .. } if rule_id == id => Ok((next, id)),
        decision => {
            let name = next
                .rules
                .iter()
                .find(|rule| Some(rule.id.as_str()) == decision.rule_id())
                .map_or("", |rule| rule.name.as_str());
            Err(err(format!(
                "Burada “{name}” kuralı öncelikli. Ana pencereden düzenleyebilirsin."
            )))
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::search::Kind;

    fn music() -> MusicItem {
        MusicItem {
            kind: Kind::Playlist,
            title: "Focus".into(),
            artist: "Deskody".into(),
            url: "spotify:playlist:37i9dQZF1DWZeKCadgRdKQ".into(),
        }
    }
    fn code() -> Context {
        Context {
            app: "Code".into(),
            app_id: "com.microsoft.VSCode".into(),
            ..Context::default()
        }
    }
    fn app(id: &str) -> InstalledApplication {
        InstalledApplication {
            id: id.into(),
            name: id.into(),
            aliases: vec![],
        }
    }
    fn rule(id: &str, priority: i32, matcher: Matcher, action: Action) -> Rule {
        Rule {
            id: id.into(),
            name: id.into(),
            enabled: true,
            priority,
            matcher,
            action,
        }
    }
    fn play() -> Action {
        Action::Play {
            playlist: None,
            track_label: None,
        }
    }
    fn settings(rules: Vec<Rule>) -> Settings {
        Settings {
            rules,
            ..Settings::default()
        }
    }
    fn playlist(settings: &Settings, id: &str) -> Option<String> {
        settings.rules.iter().find(|r| r.id == id).and_then(|r| {
            let Action::Play { playlist, .. } = &r.action else {
                return None;
            };
            playlist.clone()
        })
    }

    #[test]
    fn a_new_application_gets_one_rule_that_later_choices_update() {
        let (saved, id) = rule_for(&settings(vec![]), &code(), &music()).unwrap();
        assert_eq!(saved.rules.len(), 1);
        assert_eq!(saved.rules[0].name, "Code");
        assert_eq!(playlist(&saved, &id), Some(music().url));
        let song = MusicItem {
            url: "spotify:track:4LhgwcTWwJQc6DFTkLXVEc".into(),
            ..music()
        };
        let (again, same) = rule_for(&saved, &code(), &song).unwrap();
        assert_eq!((again.rules.len(), &same), (1, &id));
        assert_eq!(playlist(&again, &id), Some(song.url));
    }

    #[test]
    fn a_rule_shared_with_other_applications_is_left_alone() {
        let shared = Matcher::Apps(vec![app("com.microsoft.VSCode"), app("com.apple.Preview")]);
        let before = settings(vec![rule("shared", 70, shared, play())]);
        let (saved, id) = rule_for(&before, &code(), &music()).unwrap();
        assert_eq!(saved.rules[0], before.rules[0]);
        assert_eq!(saved.rules[1].id, id);
        assert_eq!(saved.rules[1].priority, 71);
    }

    #[test]
    fn a_disabled_rule_for_the_application_is_used_again() {
        let mut own = rule("own", 10, Matcher::App("Code".into()), play());
        own.enabled = false;
        let (saved, id) = rule_for(&settings(vec![own]), &code(), &music()).unwrap();
        assert_eq!((saved.rules.len(), id.as_str()), (1, "own"));
        assert!(saved.rules[0].enabled);
    }

    #[test]
    fn a_rule_that_would_not_decide_here_is_refused() {
        let pause = rule("Quiet", 1, Matcher::App("Code".into()), Action::Pause);
        let error = rule_for(&settings(vec![pause]), &code(), &music()).unwrap_err();
        assert!(error.to_string().contains("Quiet"));
        let site = rule("Site", 90, Matcher::Domain("github.com".into()), play());
        let context = Context {
            url: Some("https://github.com/".into()),
            ..code()
        };
        assert!(rule_for(&settings(vec![site]), &context, &music()).is_err());
        assert!(rule_for(&settings(vec![]), &Context::default(), &music()).is_err());
    }
}
