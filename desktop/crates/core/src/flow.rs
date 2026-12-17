#[derive(Clone, Debug, PartialEq, Eq)]
pub struct RecordRequest {
    pub app: Option<String>,
    pub with_screen: Option<bool>,
    pub source: &'static str,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum FlowPhase {
    #[default]
    Idle,
    Starting,
    Stopping,
}

#[derive(Debug, PartialEq, Eq)]
pub enum RecordDecision {
    Begin,
    AfterStop,
    Refuse,
}

#[derive(Debug, Default)]
pub struct RecordingFlow {
    pub phase: FlowPhase,
    pub terminating: bool,
    pending: Option<RecordRequest>,
}

impl RecordingFlow {
    pub fn busy(&self, recorder_active: bool) -> bool {
        recorder_active || self.phase != FlowPhase::Idle
    }

    pub fn record(&mut self, request: &RecordRequest, recorder_active: bool) -> RecordDecision {
        if self.terminating {
            return RecordDecision::Refuse;
        }
        if self.phase == FlowPhase::Stopping {
            self.pending = Some(request.clone());
            return RecordDecision::AfterStop;
        }
        if self.busy(recorder_active) {
            return RecordDecision::Refuse;
        }
        self.phase = FlowPhase::Starting;
        RecordDecision::Begin
    }

    pub fn start_finished(&mut self) {
        if self.phase == FlowPhase::Starting {
            self.phase = FlowPhase::Idle;
        }
    }

    pub fn stop(&mut self, recorder_active: bool) -> bool {
        let stoppable =
            self.phase == FlowPhase::Starting || (self.phase == FlowPhase::Idle && recorder_active);
        if stoppable {
            self.phase = FlowPhase::Stopping;
        }
        stoppable
    }

    pub fn stop_finished(&mut self) -> Option<RecordRequest> {
        self.phase = FlowPhase::Idle;
        self.pending.take().filter(|_| !self.terminating)
    }

    pub fn withdraw_pending(&mut self) {
        self.pending = None;
    }

    pub fn terminate(&mut self) {
        self.terminating = true;
        self.pending = None;
    }
}

#[cfg(test)]
mod tests {
    use super::{FlowPhase, RecordDecision, RecordRequest, RecordingFlow};

    fn request() -> RecordRequest {
        RecordRequest { app: None, with_screen: None, source: "menu" }
    }

    #[test]
    fn a_second_request_waits_for_the_first_recording_to_close() {
        let mut flow = RecordingFlow::default();
        assert_eq!(flow.record(&request(), false), RecordDecision::Begin);
        assert_eq!(flow.record(&request(), false), RecordDecision::Refuse);
        flow.start_finished();
        assert_eq!(flow.record(&request(), true), RecordDecision::Refuse);
        assert!(flow.stop(true) && !flow.stop(true));
        assert_eq!(flow.record(&request(), true), RecordDecision::AfterStop);
        assert_eq!(flow.stop_finished(), Some(request()));
        assert_eq!(flow.phase, FlowPhase::Idle);
        assert!(!flow.stop(false));
    }

    #[test]
    fn nothing_starts_once_the_app_is_quitting() {
        let mut flow = RecordingFlow::default();
        flow.record(&request(), false);
        flow.stop(false);
        flow.record(&request(), false);
        flow.terminate();
        assert_eq!(flow.stop_finished(), None);
        assert_eq!(flow.record(&request(), false), RecordDecision::Refuse);
        assert!(!flow.busy(false) && flow.busy(true));
    }

    #[test]
    fn a_withdrawn_request_does_not_start_later() {
        let mut flow = RecordingFlow::default();
        flow.record(&request(), false);
        flow.stop(false);
        flow.record(&request(), false);
        flow.withdraw_pending();
        assert_eq!(flow.stop_finished(), None);
    }
}
