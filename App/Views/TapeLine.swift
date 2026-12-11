import SwiftUI

struct TapeLine:View {
    let samples:[Double?]
    var signed=false
    var body:some View {
        Canvas { ctx,size in
            let values=samples.compactMap{$0}
            guard var lo=values.min(),var hi=values.max() else{return}
            if signed {hi=max(abs(lo),abs(hi));lo = -hi}
            func y(_ value:Double)->CGFloat {hi==lo ? size.height/2 : 2+(size.height-4)*(hi-value)/(hi-lo)}
            if signed {
                var zero=Path();zero.move(to:.init(x:0,y:y(0)));zero.addLine(to:.init(x:size.width,y:y(0)))
                ctx.stroke(zero,with:.color(Ink.muted),style:StrokeStyle(lineWidth:1,dash:[5,5]))
            }
            var line=Path(),connected=false
            for (i,v) in samples.enumerated(){
                guard let v else{connected=false;continue}
                let pt=CGPoint(x:size.width*Double(i)/Double(max(1,samples.count-1)),y:y(v))
                if connected{line.addLine(to:pt)}else{line.move(to:pt);ctx.fill(Path(ellipseIn:CGRect(x:pt.x-1.5,y:pt.y-1.5,width:3,height:3)),with:.color(Ink.paper))}
                connected=true
            }
            ctx.stroke(line,with:.color(Ink.paper),lineWidth:3)
        }.accessibilityHidden(true)
    }
}
