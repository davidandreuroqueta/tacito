#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Process {
    pub id: u32,
    pub parent: u32,
    pub name: String,
}

#[cfg(windows)]
pub fn running() -> Vec<Process> {
    use windows::Win32::Foundation::CloseHandle;
    use windows::Win32::System::Diagnostics::ToolHelp::{
        CreateToolhelp32Snapshot, PROCESSENTRY32W, Process32FirstW, Process32NextW, TH32CS_SNAPPROCESS,
    };
    let Ok(snapshot) = (unsafe { CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0) }) else {
        return Vec::new();
    };
    let size = u32::try_from(size_of::<PROCESSENTRY32W>()).unwrap_or_default();
    let mut entry = PROCESSENTRY32W { dwSize: size, ..PROCESSENTRY32W::default() };
    let mut found = Vec::new();
    let mut more = unsafe { Process32FirstW(snapshot, &mut entry) };
    while more.is_ok() {
        let length = entry.szExeFile.iter().position(|unit| *unit == 0).unwrap_or(entry.szExeFile.len());
        found.push(Process {
            id: entry.th32ProcessID,
            parent: entry.th32ParentProcessID,
            name: String::from_utf16_lossy(&entry.szExeFile[..length]),
        });
        more = unsafe { Process32NextW(snapshot, &mut entry) };
    }
    let _ = unsafe { CloseHandle(snapshot) };
    found
}

pub fn tree(root: u32, running: &[Process]) -> Vec<u32> {
    let mut found = vec![root];
    let mut next = 0;
    while next < found.len() {
        let parent = found[next];
        for process in running.iter().filter(|process| process.parent == parent) {
            if !found.contains(&process.id) {
                found.push(process.id);
            }
        }
        next += 1;
    }
    found
}

#[cfg(test)]
mod tests {
    use super::{Process, tree};

    #[test]
    fn a_tree_has_the_children_of_the_children_once() {
        let process = |id, parent| Process { id, parent, name: String::new() };
        let running = [process(1, 4), process(2, 1), process(3, 2), process(4, 3), process(9, 8)];
        assert_eq!(tree(1, &running), [1, 2, 3, 4]);
        assert_eq!(tree(9, &running), [9]);
    }

    #[cfg(windows)]
    #[test]
    fn this_process_is_running() {
        let own = std::process::id();
        assert!(super::running().iter().any(|process| process.id == own && process.name.ends_with(".exe")));
    }
}
