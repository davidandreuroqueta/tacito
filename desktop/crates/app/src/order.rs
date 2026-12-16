use std::sync::mpsc::Sender;
use tacito_engine::Message;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Order {
    Open,
    Notes,
    Quit,
}

impl Order {
    pub fn from_arguments(arguments: &[String]) -> Option<Order> {
        match arguments.first().map(String::as_str) {
            Some("--background") => None,
            Some("--notes") => Some(Order::Notes),
            Some("--quit") => Some(Order::Quit),
            _ => Some(Order::Open),
        }
    }

    pub fn name(self) -> &'static str {
        match self {
            Order::Open => "open",
            Order::Notes => "notes",
            Order::Quit => "quit",
        }
    }

    pub fn named(name: &str) -> Option<Order> {
        [Order::Open, Order::Notes, Order::Quit].into_iter().find(|order| order.name() == name)
    }

    pub fn deliver(self, engine: &Sender<Message>) {
        let message = match self {
            Order::Open => Message::Reopen,
            Order::Notes => Message::NotesShortcut,
            Order::Quit => Message::Quit,
        };
        let _ = engine.send(message);
    }
}

#[cfg(test)]
mod tests {
    use super::Order;

    fn order(arguments: &[&str]) -> Option<Order> {
        let arguments: Vec<String> = arguments.iter().map(|argument| (*argument).to_owned()).collect();
        Order::from_arguments(&arguments)
    }

    #[test]
    fn only_the_background_start_shows_nothing() {
        assert_eq!(order(&["--background"]), None);
        assert_eq!(order(&[]), Some(Order::Open));
        assert_eq!(order(&["--notes"]), Some(Order::Notes));
        assert_eq!(order(&["--quit"]), Some(Order::Quit));
        assert_eq!(order(&["--unknown"]), Some(Order::Open));
    }

    #[test]
    fn an_order_survives_the_trip_to_the_running_instance() {
        for order in [Order::Open, Order::Notes, Order::Quit] {
            assert_eq!(Order::named(order.name()), Some(order));
        }
        assert_eq!(Order::named("record"), None);
    }
}
