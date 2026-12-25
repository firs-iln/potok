import SwiftUI

// A fan of video frames and a stack of oscilloscope traces. Both use a
// common projection and change phase only while the pointer is over a mode.
struct Signal: View, Animatable {
    let audio: Bool
    var phase: Double
    var animatableData: Double {
        get { phase }
        set { phase = newValue }
    }
    @Environment(\.colorScheme) var scheme
    var body: some View {
        let f = Finish(scheme)
        Canvas { context, size in
            context.translateBy(x:size.width/2,y:size.height/2)
            let scale = min(size.width/208,size.height/112)
            context.scaleBy(x:scale,y:scale)
            if audio {
                wave(&context,f)
            } else {
                frames(&context,f)
            }
        }.accessibilityHidden(true)
    }

    private func frames(_ c: inout GraphicsContext,_ f: Finish) {
        for i in 0...13 {
            let t = Double(i)/13
            let a = (t-0.64)*0.46 + phase*0.12
            let dx = (t-0.5)*(76 + phase*6)
            let dy = (0.5-t)*7 + 4*sin(t*Double.pi)
            var rect = Path(roundedRect:CGRect(x:-47,y:-30,width:94,height:60),cornerRadius:4)
            let trx = CGAffineTransform(a:0.91,b:-0.19+a,c:0.27-a,d:1,tx:dx,ty:dy)
            rect = rect.applying(trx)
            let front = i == 13
            if !front {
                c.fill(rect,with:.color(f.paper.opacity(0.52)))
                c.stroke(rect,with:.color(f.ink.opacity(0.28 + t*0.55)),lineWidth:1.05)
            } else {
                c.drawLayer { halo in
                    halo.addFilter(.blur(radius:10))
                    halo.fill(rect,with:.color(f.accent.opacity(0.17+phase*0.11)))
                }
                c.fill(rect,with:.linearGradient(Gradient(colors:[f.accent.opacity(0.70),f.accent]),
                                                   startPoint:CGPoint(x:6,y:-27),endPoint:CGPoint(x:64,y:28)))
                c.stroke(rect,with:.color(f.accent),lineWidth:1.0)
                var tri = Path()
                tri.move(to:CGPoint(x:-6,y:-10))
                tri.addLine(to:CGPoint(x:11,y:0))
                tri.addLine(to:CGPoint(x:-6,y:10))
                tri.closeSubpath()
                let play = tri.applying(trx)
                c.fill(play,with:.color(.white))
                c.stroke(play,with:.color(.white),style:StrokeStyle(lineWidth:2,lineJoin:.round))
            }
        }
    }

    private func wave(_ c: inout GraphicsContext,_ f: Finish) {
        for i in 0...23 {
            let t = Double(i)/23
            var line = Path()
            for j in 0...170 {
                let x = Double(j)/170
                let envelope = pow(sin(x*Double.pi),1.45)
                let angle = x*Double.pi*4.5 - 2.4*t - phase*0.92
                let y = (t-0.5)*22 + envelope * (sin(angle)*34 + 6*cos(angle*1.9+t*3))
                let p = CGPoint(x:(x-0.5)*187 + (t-0.5)*12,y:y)
                if j == 0 {line.move(to:p)} else {line.addLine(to:p)}
            }
            if i == 23 {
                c.drawLayer { halo in
                    halo.addFilter(.blur(radius:4))
                    halo.stroke(line,with:.color(f.accent.opacity(0.42+phase*0.19)),lineWidth:5)
                }
                c.stroke(line,with:.color(f.accent),style:StrokeStyle(lineWidth:2.6,lineCap:.round))
            } else {
                c.stroke(line,with:.color(f.ink.opacity(0.18 + t*0.56)),lineWidth:0.86)
            }
        }
    }
}
