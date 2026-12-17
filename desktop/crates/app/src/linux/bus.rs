use super::notices::{self, Notices};
use crate::order::Order;
use signal_hook::consts::{SIGHUP, SIGINT, SIGTERM};
use signal_hook::iterator::Signals;
use std::collections::HashMap;
use std::sync::Arc;
use std::sync::mpsc::Sender;
use std::thread;
use tacito_core::log;
use tacito_engine::Message;
use zbus::blocking::fdo::DBusProxy;
use zbus::blocking::{Connection, MessageIterator, Proxy, connection};
use zbus::fdo::{RequestNameFlags, RequestNameReply};
use zbus::message::Type;
use zbus::zvariant::OwnedValue;
use zbus::{MatchRule, interface};

const NAME: &str = "io.github.davidandreuroqueta.Tacito";
const PATH: &str = "/io/github/davidandreuroqueta/Tacito";
const BUS: &str = "org.freedesktop.DBus";
const APPLICATION: &str = "org.freedesktop.Application";

const ORDERS: [(&str, Order); 3] = [("open", Order::Open), ("notes", Order::Notes), ("quit", Order::Quit)];

pub enum Claim {
    First(Connection),
    Delivered,
    Alone,
}

struct Application(Sender<Message>);

#[interface(name = "org.freedesktop.Application")]
impl Application {
    fn activate(&self, _platform_data: HashMap<String, OwnedValue>) {
        Order::Open.deliver(&self.0);
    }

    fn open(&self, _addresses: Vec<String>, _platform_data: HashMap<String, OwnedValue>) {
        Order::Open.deliver(&self.0);
    }

    fn activate_action(
        &self,
        action_name: &str,
        _parameter: Vec<OwnedValue>,
        _platform_data: HashMap<String, OwnedValue>,
    ) {
        if let Some(order) = named(action_name) {
            order.deliver(&self.0);
        }
    }
}

fn name(order: Order) -> &'static str {
    ORDERS.iter().find(|(_, known)| *known == order).map_or("", |(name, _)| name)
}

fn named(name: &str) -> Option<Order> {
    ORDERS.iter().find(|(known, _)| *known == name).map(|(_, order)| *order)
}

pub fn claim(order: Option<Order>, engine: &Sender<Message>) -> Claim {
    match first_or_deliver(order, engine) {
        Ok(claim) => claim,
        Err(error) => {
            log!("dbus: the session bus is not available: {error}");
            Claim::Alone
        }
    }
}

fn first_or_deliver(order: Option<Order>, engine: &Sender<Message>) -> zbus::Result<Claim> {
    let connection = connection::Builder::session()?.serve_at(PATH, Application(engine.clone()))?.build()?;
    let flags = RequestNameFlags::DoNotQueue.into();
    match DBusProxy::new(&connection)?.request_name(NAME.try_into()?, flags) {
        Ok(RequestNameReply::PrimaryOwner | RequestNameReply::AlreadyOwner) => Ok(Claim::First(connection)),
        Ok(_) => {
            if let Some(order) = order {
                let running = Proxy::new(&connection, NAME, PATH, APPLICATION)?;
                let nothing: HashMap<String, OwnedValue> = HashMap::new();
                let parameter: Vec<OwnedValue> = Vec::new();
                running.call_method("ActivateAction", &(name(order), parameter, nothing))?;
            }
            Ok(Claim::Delivered)
        }
        Err(error) => Err(error.into()),
    }
}

pub fn quit_on_signals(engine: &Sender<Message>) {
    let engine = engine.clone();
    match Signals::new([SIGTERM, SIGINT, SIGHUP]) {
        Ok(mut signals) => {
            let wait = move || {
                if signals.forever().next().is_some() {
                    let _ = engine.send(Message::Quit);
                }
            };
            let _ = thread::Builder::new().name("signals".into()).stack_size(64 * 1024).spawn(wait);
        }
        Err(error) => log!("signals: {error}"),
    }
}

pub fn listen(connection: &Connection, notices: &Arc<Notices>, engine: &Sender<Message>) {
    let (connection, notices, engine) = (connection.clone(), Arc::clone(notices), engine.clone());
    let follow = move || {
        if let Err(error) = follow_signals(&connection, &notices, &engine) {
            log!("dbus: the signals are not heard: {error}");
        }
    };
    let _ = thread::Builder::new().name("dbus-signals".into()).stack_size(256 * 1024).spawn(follow);
}

fn follow_signals(connection: &Connection, notices: &Notices, engine: &Sender<Message>) -> zbus::Result<()> {
    let signals = || MatchRule::builder().msg_type(Type::Signal);
    let messages = MessageIterator::from(connection);
    let bus = DBusProxy::new(connection)?;
    for rule in [
        signals().interface(BUS)?.member("NameOwnerChanged")?.arg(0, notices::SERVICE)?.build(),
        signals().interface(notices::SERVICE)?.build(),
    ] {
        bus.add_match_rule(rule)?;
    }
    notices.look_for_service();
    for message in messages {
        let message = message?;
        let header = message.header();
        let (Some(interface), Some(member)) = (header.interface(), header.member()) else { continue };
        match (interface.as_str(), member.as_str()) {
            (BUS, "NameOwnerChanged") => {
                let changed: Result<(String, String, String), _> = message.body().deserialize();
                if changed.is_ok_and(|(name, _, _)| name == notices::SERVICE) {
                    notices.look_for_service();
                }
            }
            (notices::SERVICE, member) => {
                if let Some((id, action)) = notices.answer(member, &message) {
                    let _ = engine.send(Message::Notified { id, action });
                }
            }
            _ => {}
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{name, named};
    use crate::order::Order;

    #[test]
    fn an_order_survives_the_trip_to_the_running_instance() {
        for order in [Order::Open, Order::Notes, Order::Quit] {
            assert_eq!(named(name(order)), Some(order));
        }
        assert_eq!(named("record"), None);
    }
}
