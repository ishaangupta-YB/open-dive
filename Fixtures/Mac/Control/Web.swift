import AppKit
import WebKit

final class WebLog: NSObject, WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        record("web", quoted("\(message.body)"))
    }
}

/// A page whose button can be replaced in place, and an input that keeps its own copy of the text, as React does.
@MainActor func webScene(_ arguments: [String]) {
    recordEvents()
    let config = WKWebViewConfiguration()
    config.userContentController.add(WebLog(), name: "log")
    let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 440, height: 300), configuration: config)
    web.widthAnchor.constraint(equalToConstant: 440).isActive = true
    web.heightAnchor.constraint(equalToConstant: 300).isActive = true
    window("Web", [web]).makeFirstResponder(web)
    web.loadHTMLString("""
        <body style="font: 16px system-ui"><div id="slot"></div><p><input id="i" aria-label="Web field" style="width: 300px"></p>
        <p><select id="s" aria-label="Size"><option>Small</option><option>Medium</option><option>Large</option></select></p><script>
        const slot = document.getElementById('slot'), field = document.getElementById('i')
        const say = m => webkit.messageHandlers.log.postMessage(m)
        function put(name) {
            slot.innerHTML = `<button style="width: 200px; height: 40px">${name}</button>`
            slot.firstChild.onclick = () => say('pressed ' + name)
        }
        let state = ''
        field.addEventListener('input', () => { // slow, like a page that redraws on every change
            for (const end = performance.now() + 10; performance.now() < end;) {}
            state = field.value
        })
        document.getElementById('s').onchange = e => say('picked ' + e.target.value)
        put('Target'); say('ready')
        </script></body>
        """, baseURL: nil)
    obey(arguments.first) { words in
        if words[0] == "reset" { NSApp.activate(ignoringOtherApps: true) }
        let script = switch words[0] {
        case "swap": "put('Decoy'); say('swapped')"
        case "reset": "if (slot.textContent != 'Target') put('Target'); field.value = state = ''; field.focus()"
        case "blur": "field.blur()"
        case "value": "say('value ' + state)"
        default: ""
        }
        web.evaluateJavaScript(script + "; 0")
    }
}
