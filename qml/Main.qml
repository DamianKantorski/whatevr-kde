import QtQuick
import WhatevrKde
import "Helpers.js" as H

// What runs whether a window is open or not: the connection's state, the
// unread count, notifications and replies from them, the session the daemon
// is told about. The window itself (AppWindow.qml) comes and goes:
// Desktop.windowLoaded says when it should exist (made on demand, let go
// after a while in the tray, so its memory goes back to the system).
QtObject {
    id: app

    // the window while there is one. Made with createObject: an
    // Instantiator-made ApplicationWindow leaves Kirigami's PageRow without
    // JS globals (an empty window)
    property var window: null
    function syncWindow() {
        if (Desktop.windowLoaded && !window) {
            window = windowComponent.createObject(null, {app: app});
        } else if (!Desktop.windowLoaded && window) {
            const w = window;
            window = null;
            w.destroy();
        }
    }
    Component.onCompleted: syncWindow()
    property Component windowComponent: Component { AppWindow {} }

    readonly property bool focused: window !== null && window.active && window.visible
    readonly property bool shown: window !== null && window.visible
    // kept across windows
    property rect windowGeometry: Qt.rect(0, 0, 0, 0)
    property bool windowMaximized: false

    readonly property var connection: connectionView.object
    readonly property bool loggedIn: Client.connected && connection.state !== undefined
                                     && connection.state !== "CONNECTION_STATE_NEED_LOGIN"
                                     && connection.state !== "CONNECTION_STATE_STARTING"
    // chat id -> TypingRow, for the list and the chat header
    property var typing: ({})
    // the chat list, for the window's pane
    readonly property View chatsView: waChats

    function openChat(chatId) {
        if (!chatId)
            return;
        Desktop.raise();
        Workspace.openChat(chatId);
    }
    function showError(text) {
        if (window)
            window.showError(text);
        else
            console.warn(text);
    }

    function sendSession() {
        if (!Client.connected)
            return;
        Client.call("session_update", {
            focused: app.focused,
            active_chat_id: app.shown ? Workspace.focusChat : "",
            shows_notifications: true
        });
    }
    onFocusedChanged: sendSession()
    onShownChanged: sendSession()

    // Marks a chat read up to upTo, or up to its newest message when upTo is
    // not a full message id ("<chat address>/<id>"): the daemon takes nothing
    // less, so the newest one is looked up through a one-row messages view.
    function markChatRead(chatId, upTo) {
        if (upTo && upTo.indexOf("/") > 0) {
            Client.call("chat_mark_read", {chat_id: chatId, up_to_message_id: upTo});
            return;
        }
        newestLookup.createObject(app, {chatId: chatId});
    }

    // QtObject has no default property: everything below hangs off this list
    property list<QtObject> parts: [
        Connections {
            target: Workspace
            function onFocusChatChanged() { app.sendSession() }
        },
        Connections {
            target: Client
            function onConnectedChanged() { app.sendSession() }
            function onOpenChatRequested(chatId) { app.openChat(chatId) }
            function onActivateRequested() { Desktop.raise() }
            function onRequestFailed(method, error) {
                // background chores: nothing for the user to act on
                if (method === "session_update" || method === "chat_typing" || method === "chat_mark_read") {
                    console.warn(method, error.message);
                    return;
                }
                app.showError(qsTr("Error (%1): %2").arg(method).arg(error.message));
            }
        },
        Connections {
            target: Desktop
            function onWindowLoadedChanged() { app.syncWindow() }
            function onNotificationActivated(chatId) { app.openChat(chatId) }
            function onNotificationReplied(chatId, messageId, text) {
                // then read up to the chat's newest message as the daemon has
                // stored it. Neither id at hand works: the notification's is the
                // bare WhatsApp id (whatevrd 0.9.1), and the reply's own is not
                // stored until WhatsApp's server acks it ("no message ...").
                Client.call("send_text", {chat_id: chatId, text: text, key: Client.newKey()},
                            () => app.markChatRead(chatId, messageId));
            }
            function onQuitRequested() { Qt.quit() }
        },

        View {
            id: connectionView
            view: "connection"
            // logged out (or another account about to log in): drop every tab
            // and draft of the old one
            onObjectChanged: if (object.state === "CONNECTION_STATE_NEED_LOGIN") Workspace.reset()
        },
        View {
            id: waChats
            view: "chats"
            params: ({filter: "CHAT_FILTER_ALL"})
            limit: 500
            enabled: app.loggedIn
            onUpdated: Desktop.unread = unreadTotal()
            onReplaced: (oldId, newId) => {
                Workspace.replaceChat(oldId, newId);
            }
        },
        View {
            view: "typing"
            enabled: app.loggedIn
            onUpdated: {
                const t = {};
                for (let i = 0; i < count; ++i) {
                    const r = get(i);
                    t[r.chat_id] = r;
                }
                app.typing = t;
            }
        },

        // the daemon decides what deserves a popup; we draw it with KNotification
        View {
            id: notificationsView
            property var shown: ({})
            view: "notifications"
            enabled: app.loggedIn
            function show(id, item) {
                if (!ready || shown[id] === item.message_id)
                    return;
                if (app.focused && Workspace.isShown(item.chat_id))
                    return;
                shown[id] = item.message_id;
                Desktop.notify(item);
            }
            onRowInserted: (id, item) => show(id, item)
            onRowUpdated: (id, item) => show(id, item)
            onRowRemoved: id => {
                delete shown[id];
                Desktop.closeNotification(id);
            }
            onReadyChanged: {
                // what was pending before we came up is not news; remember it quietly
                if (!ready)
                    return;
                for (let i = 0; i < count; ++i) {
                    const r = get(i);
                    shown[r.id] = r.message_id;
                }
            }
        }
    ]

    property Component newestLookup: Component {
        View {
            id: lookup
            property string chatId
            view: "messages"
            params: ({chat_id: chatId, latest: {}})
            // a few: the newest may be our own reply, not stored yet
            limit: 5
            descending: true
            onCountChanged: {
                const newest = H.newestStored(lookup);
                if (newest) {
                    Client.call("chat_mark_read", {chat_id: chatId, up_to_message_id: newest.id});
                    lookup.destroy();
                }
            }
            onFailed: lookup.destroy()
            // an empty chat never fills: don't keep the subscription around
            property Timer giveUp: Timer { running: true; interval: 15000; onTriggered: lookup.destroy() }
        }
    }
}
