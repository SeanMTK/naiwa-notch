import AppKit

@main
struct MusicViewTests {
    @MainActor static func main() throws {
        let view = MusicView()
        var actions: [MusicAction] = []
        var opened: MusicPlayer?
        var dragging = false
        view.onAction = { actions.append($0) }
        view.onOpen = { opened = $0 }
        view.onDragging = { dragging = $0 }
        view.visible = true
        let transport = view.subviews.compactMap { $0 as? NSButton }.filter { !($0 is ClearActionButton) }
        let cover = view.subviews.compactMap { $0 as? ClearActionButton }.first!
        let launchers = view.subviews.compactMap { $0 as? StyledPillButton }
        let song = MusicTrack(player:.apple, title:"sample", playing:true, duration:200, elapsed:50)
        func event(_ type:NSEvent.EventType, x:CGFloat) -> NSEvent {
            let local = CGPoint(x:x, y:(view.bounds.height * 0.524).rounded())
            return NSEvent.mouseEvent(with:type, location:view.convert(local,to:nil), modifierFlags:[],
                timestamp:1,windowNumber:0,context:nil,eventNumber:1,clickCount:1,pressure:1)!
        }

        for size in RoomSize.allCases {
            view.frame = CGRect(origin:.zero,size:CGSize(width:size.canvas.width-24,height:size.canvas.height-32))
            for theme in AppTheme.allCases {
                view.theme = theme
                view.update(nil)
                view.layout()
                precondition(cover.isHidden && transport.allSatisfy { $0.isHidden })
                for (player, button) in zip(MusicPlayer.allCases, launchers) {
                    precondition(!button.isHidden && view.bounds.contains(button.frame))
                    button.onClick?()
                    precondition(opened == player)
                }
                view.update(song)
                view.layout()
                _ = cover.target?.perform(cover.action!, with:cover)
                precondition(!cover.isHidden && opened == .apple)
                precondition(launchers.allSatisfy { $0.isHidden })
                actions.removeAll()
                for button in transport {
                    precondition(button.isEnabled && !button.isHidden && view.bounds.contains(button.frame))
                    _ = button.target?.perform(button.action!, with:button)
                }
                precondition(actions == [.shuffle,.previous,.toggle,.next,.cycle])
                actions.removeAll()
                view.mouseDown(with:event(.leftMouseDown,x:view.bounds.midX))
                precondition(dragging && actions.isEmpty)
                view.mouseUp(with:event(.leftMouseUp,x:view.bounds.midX))
                precondition(!dragging && actions == [.seek(100)])
                view.mouseDown(with:event(.leftMouseDown,x:view.bounds.midX))
                view.mouseDragged(with:event(.leftMouseDragged,x:-55))
                view.mouseUp(with:event(.leftMouseUp,x:-55))
                precondition(actions.last == .seek(0))
                actions.removeAll()
                view.mouseDown(with:event(.leftMouseDown,x:view.bounds.midX))
                view.update(MusicTrack(player:.qq,title:"different",playing:false))
                view.mouseUp(with:event(.leftMouseUp,x:view.bounds.midX))
                precondition(!dragging && actions.isEmpty)
                precondition(transport.map(\.isEnabled) == [false,true,true,true,false])
                view.mouseDown(with:event(.leftMouseDown,x:view.bounds.midX))
                precondition(!dragging)
            }
        }
        view.visible = false
        print("PASS music UI sizes, themes, empty state, controls, cover, scrubbing, change during drag and disabled actions")
    }
}
