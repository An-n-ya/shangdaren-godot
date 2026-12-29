mod room;
use axum::{
    Router,
    extract::{
        State,
        ws::{Message, WebSocket, WebSocketUpgrade},
    },
    response::Response,
    routing::get,
};
use room::{Guest, Room};
use sdr::{Rules, Strategy};
use serde_json::{Value, json};
use std::{
    collections::HashMap,
    sync::{Arc, Mutex},
    time::{Duration, Instant},
};
use tokio::{
    sync::Semaphore,
    time::{interval, timeout},
};

#[derive(Clone)]
struct Lobby {
    rooms: Arc<Mutex<HashMap<String, Room>>>,
    rules: &'static Rules,
    limit: Arc<Semaphore>,
}
impl Lobby {
    fn enter(&self, msg: &Value, connection: u64) -> Result<(String, usize), &'static str> {
        let key = msg["key"]
            .as_str()
            .filter(|k| k.len() == 64 && k.bytes().all(|b| b.is_ascii_hexdigit()))
            .ok_or("身份无效")?;
        let name: String = msg["name"]
            .as_str()
            .unwrap_or("")
            .chars()
            .filter(|c| !c.is_control())
            .take(4)
            .collect();
        let guest = Guest {
            key: key.to_owned(),
            name: if name.trim().is_empty() {
                "茶友".into()
            } else {
                name
            },
            connection,
            away: None,
            ready: false,
            delegated: false,
        };
        let mut rooms = self.rooms.lock().unwrap();
        let existing = rooms.iter().find_map(|(id, room)| {
            room.locate(key)
                .map(|i| (id.clone(), i, room.seats[i].as_ref().unwrap().delegated))
        });
        let requested = msg["room"].as_str().unwrap_or("");
        let id = match (msg["op"].as_str(), &existing) {
            (Some("resume"), Some((id, _, _))) if requested.is_empty() || requested == id => {
                id.clone()
            }
            (Some("join" | "create"), Some((id, _, false))) => id.clone(),
            (Some("create"), _) => {
                if rooms.len() >= 100 {
                    return Err("茶室已满");
                }
                let mut id;
                loop {
                    id = rand::random_range(100000..1000000).to_string();
                    if !rooms.contains_key(&id) {
                        break;
                    }
                }
                rooms.insert(id.clone(), Room::new(Instant::now()));
                id
            }
            (Some("join"), _) => requested.to_owned(),
            _ => return Err("原房间已结束"),
        };
        let r = rooms.get_mut(&id).ok_or("找不到房间，请核对房间号")?;
        let i = r.join(guest)?;
        // A typo or a full room must not forfeit the delegated seat.
        if let Some((old, seat, true)) = existing
            && old != id
        {
            rooms.get_mut(&old).unwrap().leave(seat);
        }
        Ok((id, i))
    }
}
async fn send(ws: &mut WebSocket, body: Value) -> bool {
    matches!(
        timeout(
            Duration::from_secs(4),
            ws.send(Message::Text(body.to_string().into()))
        )
        .await,
        Ok(Ok(()))
    )
}
async fn session(mut ws: WebSocket, lobby: Lobby) {
    let Some(Ok(Message::Text(raw))) = timeout(Duration::from_secs(8), ws.recv())
        .await
        .ok()
        .flatten()
    else {
        return;
    };
    let connection = rand::random();
    let Ok(msg) = serde_json::from_str(&raw) else {
        return;
    };
    let (id, i) = match lobby.enter(&msg, connection) {
        Ok(v) => v,
        Err(error) => {
            send(&mut ws, json!({"error":error,"exit":true})).await;
            // Let mobile peers consume the last text frame before TCP shutdown.
            let _ = timeout(Duration::from_secs(2), ws.recv()).await;
            return;
        }
    };
    let mut poll = interval(Duration::from_millis(65));
    let mut last = Instant::now();
    let mut revision = 0;
    let mut budget = 30u32;
    loop {
        let body = tokio::select! {
            _=poll.tick()=>{
                if last.elapsed().as_secs()>18{break}
                budget=(budget+1).min(30);
                let rooms=lobby.rooms.lock().unwrap();
                let Some(r)=rooms.get(&id) else {break};
                if r.seats[i].as_ref().map(|p|p.connection)!=Some(connection){break}
                if r.revision==revision{continue}
                revision=r.revision;
                r.snapshot(&id,i,Instant::now())
            }
            packet=ws.recv()=>{
                if budget==0{break}
                budget-=1;
                let Some(Ok(Message::Text(raw)))=packet else{break};
                let Ok(msg)=serde_json::from_str::<Value>(&raw) else{break};
                last=Instant::now();
                let mut rooms=lobby.rooms.lock().unwrap();
                let Some(r)=rooms.get_mut(&id) else{break};
                if r.seats[i].as_ref().map(|p|p.connection)!=Some(connection){break}
                match msg["op"].as_str(){
                    Some("ping")=>json!({"pong":true}),
                    Some("delegate") if r.delegate(i,last)=>json!({"exit":true,"keep":true}),
                    Some("leave")=>{r.leave(i);json!({"exit":true})},
                    _=>{
                        match r.command(i,&msg,lobby.rules,last){
                            Ok(())=>continue,
                            Err(e)=>{revision=0;json!({"error":e})}
                        }
                    }
                }
            }
        };
        let exit = body["exit"] == true;
        if !send(&mut ws, body).await {
            break;
        }
        if exit {
            let _ = timeout(Duration::from_secs(2), ws.recv()).await;
            break;
        }
    }
    if let Some(r) = lobby.rooms.lock().unwrap().get_mut(&id)
        && let Some(p) = &mut r.seats[i]
        && p.connection == connection
        && p.away.is_none()
    {
        p.away = Some(Instant::now());
        r.revision += 1;
    }
}
async fn upgrade(State(lobby): State<Lobby>, ws: WebSocketUpgrade) -> Response {
    ws.max_frame_size(2048)
        .max_message_size(2048)
        .on_upgrade(move |ws| async move {
            if let Ok(_permit) = lobby.limit.try_acquire() {
                session(ws, lobby.clone()).await
            }
        })
}
#[tokio::main]
async fn main() {
    let rules: &Rules = Box::leak(Box::new(Rules::enshi()));
    let lobby = Lobby {
        rooms: Default::default(),
        rules,
        limit: Arc::new(Semaphore::new(320)),
    };
    let rooms = lobby.rooms.clone();
    tokio::spawn(async move {
        let mut ai = Strategy::new(rules);
        let mut timer = interval(Duration::from_millis(50));
        loop {
            timer.tick().await;
            rooms.lock().unwrap().retain(|_, r| {
                let now = Instant::now();
                r.tick(now, &mut ai);
                r.seats.iter().any(Option::is_some) && now - r.touched < Duration::from_secs(7200)
            });
        }
    });
    let listener = tokio::net::TcpListener::bind("127.0.0.1:17846")
        .await
        .unwrap();
    axum::serve(
        listener,
        Router::new()
            .route("/shangdaren/v1", get(upgrade))
            .with_state(lobby),
    )
    .await
    .unwrap();
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn switch_only_releases_the_previous_seat_after_success() {
        let lobby = Lobby {
            rooms: Default::default(),
            rules: Box::leak(Box::new(Rules::enshi())),
            limit: Arc::new(Semaphore::new(4)),
        };
        let key = "a".repeat(64);
        let create = json!({"op":"create","key":key});
        let (id, seat) = lobby.enter(&create, 1).unwrap();
        lobby
            .enter(&json!({"op":"join","room":id,"key":"b".repeat(64)}), 2)
            .unwrap();
        {
            let mut rooms = lobby.rooms.lock().unwrap();
            let r = rooms.get_mut(&id).unwrap();
            let now = Instant::now();
            for i in [1, 0] {
                r.command(
                    i,
                    &json!({"op":"ready","ready":true,"round":0}),
                    lobby.rules,
                    now,
                )
                .unwrap();
            }
            assert!(r.delegate(seat, now));
        }
        assert!(
            lobby
                .enter(&json!({"op":"join","room":"000000","key":key}), 3)
                .is_err()
        );
        assert_eq!(lobby.rooms.lock().unwrap()[&id].locate(&key), Some(seat));
        let (next, _) = lobby.enter(&create, 4).unwrap();
        assert_ne!(id, next);
        assert_eq!(lobby.rooms.lock().unwrap()[&id].locate(&key), None);
        assert!(
            lobby
                .enter(&json!({"op":"resume","room":id,"key":key}), 5)
                .is_err()
        );
    }
}
