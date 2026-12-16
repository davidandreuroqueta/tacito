use tacito_core::config::MeetingApp;
use tacito_core::processes::{self, Process};
use wasapi::{DeviceEnumerator, Direction, SessionState};

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Endpoint {
    pub id: String,
    pub name: String,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Hearing {
    pub endpoint: Endpoint,
    pub process: u32,
}

fn endpoint(device: &wasapi::Device) -> Option<Endpoint> {
    Some(Endpoint { id: device.get_id().ok()?, name: device.get_friendlyname().ok()? })
}

pub fn default_endpoint(direction: Direction) -> Option<Endpoint> {
    endpoint(&DeviceEnumerator::new().ok()?.get_default_device(direction).ok()?)
}

pub fn active_sessions(direction: Direction) -> Vec<Hearing> {
    let devices = DeviceEnumerator::new().and_then(|all| all.get_device_collection(direction));
    let Ok(devices) = devices else { return Vec::new() };
    devices.into_iter().flatten().flat_map(|device| sessions_of(&device).unwrap_or_default()).collect()
}

fn sessions_of(device: &wasapi::Device) -> Option<Vec<Hearing>> {
    let endpoint = endpoint(device)?;
    let sessions = device.get_iaudiosessionmanager().ok()?.get_audiosessionenumerator().ok()?;
    let active = sessions
        .into_iter()
        .flatten()
        .filter(|session| matches!(session.get_state(), Ok(SessionState::Active)));
    let processes = active.filter_map(|session| session.get_process_id().ok());
    Some(processes.map(|process| Hearing { endpoint: endpoint.clone(), process }).collect())
}

pub fn microphone_of(app: &MeetingApp) -> Option<Endpoint> {
    let running = processes::running();
    let family = family(app, &running);
    let hearing = active_sessions(Direction::Capture);
    hearing.into_iter().find(|hearing| family.contains(&hearing.process)).map(|hearing| hearing.endpoint)
}

pub fn root_of(app: &MeetingApp) -> Option<u32> {
    let running = processes::running();
    let roots = roots(app, &running);
    let speaking: Vec<u32> = [Direction::Render, Direction::Capture]
        .into_iter()
        .flat_map(active_sessions)
        .map(|hearing| hearing.process)
        .collect();
    busiest(&roots, &speaking, &running)
}

fn roots(app: &MeetingApp, running: &[Process]) -> Vec<u32> {
    let own: Vec<&Process> = running.iter().filter(|process| app.runs_as(&process.name)).collect();
    let is_root = |process: &&&Process| own.iter().all(|other| other.id != process.parent);
    own.iter().filter(is_root).map(|process| process.id).collect()
}

fn family(app: &MeetingApp, running: &[Process]) -> Vec<u32> {
    roots(app, running).into_iter().flat_map(|root| processes::tree(root, running)).collect()
}

fn busiest(roots: &[u32], speaking: &[u32], running: &[Process]) -> Option<u32> {
    let weight = |root: &u32| {
        let tree = processes::tree(*root, running);
        (tree.iter().any(|process| speaking.contains(process)), tree.len())
    };
    roots.iter().copied().max_by_key(weight)
}

#[cfg(test)]
mod tests {
    use super::{busiest, family, roots};
    use tacito_core::config::MeetingApp;
    use tacito_core::processes::Process;

    fn process(id: u32, parent: u32, name: &str) -> Process {
        Process { id, parent, name: name.into() }
    }

    fn running() -> Vec<Process> {
        vec![
            process(4, 0, "explorer.exe"),
            process(10, 4, "ms-teams.exe"),
            process(11, 10, "msedgewebview2.exe"),
            process(12, 11, "msedgewebview2.exe"),
            process(20, 4, "ms-teams.exe"),
            process(21, 20, "ms-teams.exe"),
            process(22, 20, "ms-teams.exe"),
            process(23, 20, "ms-teams.exe"),
        ]
    }

    fn teams() -> MeetingApp {
        MeetingApp { name: "Teams".into(), bundles: vec!["ms-teams".into()], browser: false }
    }

    #[test]
    fn the_helpers_of_an_app_belong_to_its_family() {
        assert_eq!(roots(&teams(), &running()), [10, 20]);
        assert_eq!(family(&teams(), &running()), [10, 11, 12, 20, 21, 22, 23]);
    }

    #[test]
    fn the_tree_that_makes_sound_is_recorded() {
        let running = running();
        assert_eq!(busiest(&[10, 20], &[12], &running), Some(10));
        assert_eq!(busiest(&[10, 20], &[], &running), Some(20));
        assert_eq!(busiest(&[], &[12], &running), None);
    }
}
