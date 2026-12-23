// Test only: moves, clicks, drags and presses keys. mouse move x y | click x y | drag x1 y1 x2 y2 [holdSeconds] | key code [ctrl,opt] | media code
import AppKit
let a = CommandLine.arguments, src = CGEventSource(stateID: .hidSystemState)
func p(_ i: Int) -> CGPoint { CGPoint(x: Double(a[i])!, y: Double(a[i+1])!) }
func post(_ t: CGEventType, _ at: CGPoint) { CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: at, mouseButton: .left)!.post(tap: .cghidEventTap); usleep(12000) }
func glide(_ from: CGPoint, _ to: CGPoint, _ t: CGEventType, _ n: Int = 24) { for i in 1...n { let k = CGFloat(i)/CGFloat(n); post(t, CGPoint(x: from.x+(to.x-from.x)*k, y: from.y+(to.y-from.y)*k)) } }
let here = CGEvent(source: nil)!.location
switch a[1] {
case "where": print(here)
case "move": glide(here, p(2), .mouseMoved)
case "click": glide(here, p(2), .mouseMoved, 8); post(.leftMouseDown, p(2)); usleep(40000); post(.leftMouseUp, p(2))
case "drag":
  let hold = a.count > 6 ? Double(a[6])! : 0.5
  glide(here, p(2), .mouseMoved, 8); post(.leftMouseDown, p(2)); usleep(150000)
  glide(p(2), p(4), .leftMouseDragged, 40); for _ in 0..<Int(hold*20) { post(.leftMouseDragged, p(4)); usleep(38000) }
  post(.leftMouseUp, p(4))
case "path": // path x1 y1 x2 y2 x3 y3 ... : a drag through points, holding 0.9 s at each
  var pts: [CGPoint] = []; for i in stride(from: 2, to: a.count - 1, by: 2) { pts.append(p(i)) }
  glide(here, pts[0], .mouseMoved, 8); post(.leftMouseDown, pts[0]); usleep(150000)
  for (f, t) in zip(pts, pts.dropFirst()) { glide(f, t, .leftMouseDragged, 30); for _ in 0..<20 { post(.leftMouseDragged, t); usleep(33000) } }
  post(.leftMouseUp, pts.last!)
case "key":
  var f: CGEventFlags = []; if a.count > 3 { if a[3].contains("ctrl") { f.insert(.maskControl) }; if a[3].contains("opt") { f.insert(.maskAlternate) } }
  for d in [true,false] { let e = CGEvent(keyboardEventSource: src, virtualKey: UInt16(a[2])!, keyDown: d)!; e.flags = f; e.post(tap: .cghidEventTap); usleep(20000) }
case "media":
  for s in [0xA, 0xB] { let e = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: UInt(s << 8)), timestamp: 0, windowNumber: 0, context: nil, subtype: 8, data1: (Int(a[2])! << 16) | (s << 8), data2: -1)!; e.cgEvent!.post(tap: .cghidEventTap); usleep(30000) }
default: break }
