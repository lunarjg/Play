package io.github.lunarjg.winterplanner;

import android.graphics.*;
import android.graphics.drawable.Drawable;
import android.view.*;
import android.widget.*;

/** A frosted lens over a shared, low-resolution copy of the scrolling layer. */
final class Glass extends Drawable {
    static final int BAR=0, SELECTED=1, PRIMARY=2, SEGMENT=3;
    private final Planner p;
    private final int style;
    private final Paint paint=new Paint(Paint.ANTI_ALIAS_FLAG|Paint.FILTER_BITMAP_FLAG);
    private final RectF face=new RectF();
    private final Matrix map=new Matrix();
    private final int[] xy=new int[2];
    private Shader rim,light,reflection;
    private boolean pressed;
    Glass(Planner p,int style){this.p=p;this.style=style;}
    @Override public boolean isStateful(){return true;}
    @Override protected boolean onStateChange(int[] state){
        boolean down=false;
        for(int attr:state)if(attr==android.R.attr.state_pressed)down=true;
        if(pressed==down)return false;
        pressed=down;invalidateSelf();return true;
    }
    @Override protected void onBoundsChange(Rect b){
        if(b.isEmpty())return;
        float w=b.width(),h=b.height(),line=Math.max(1,p.dp(1))*.5f;
        face.set(b);face.inset(line,line);
        rim=new LinearGradient(0,0,w*.38f,h*1.8f,new int[]{0xcaffffff,0x34ffffff,0x0affffff,0x52ffffff,0x99ffffff},
            new float[]{0,.22f,.47f,.77f,1},Shader.TileMode.MIRROR);
        light=new LinearGradient(0,0,0,h,new int[]{0x27ffffff,0x08ffffff,0x03000000,0x0fffffff},
            new float[]{0,.28f,.68f,1},Shader.TileMode.CLAMP);
        reflection=new RadialGradient(w*.82f,h*1.7f,h*1.5f,0x21ffffff,0x00ffffff,Shader.TileMode.CLAMP);
    }
    @Override public void draw(Canvas c){
        if(face.isEmpty())return;
        boolean dark=p.dark;
        float radius=Math.min(face.width(),face.height())*.5f;
        paint.setStyle(Paint.Style.FILL);paint.setShader(null);
        View host=getCallback() instanceof View?(View)getCallback():null;
        Layer layer=p.backdrop;
        boolean sample=style==BAR&&layer!=null&&layer.shader!=null&&!layer.capturing&&host!=null
            &&(host==p.nav||host.getParent()==p.header);
        if(sample){
            host.getLocationInWindow(xy);
            int x=xy[0]-layer.origin[0],y=xy[1]-layer.origin[1];
            if(y>=0&&y+face.height()<=layer.getHeight()+1){
                // Magnify the background slightly and bend it further around the perimeter.
                for(int i=0;i<3;i++){
                    float zoom=1.03f+(2-i)*.07f;
                    map.setScale(layer.step*zoom,layer.step*zoom);
                    map.postTranslate(-x*zoom+face.centerX()*(1-zoom),-y*zoom+face.centerY()*(1-zoom));
                    layer.shader.setLocalMatrix(map);
                    paint.setShader(layer.shader);paint.setAlpha(255);
                    float inset=i*p.dp(2);
                    c.drawRoundRect(face.left+inset,face.top+inset,face.right-inset,face.bottom-inset,
                        radius-inset,radius-inset,paint);
                }
                paint.setShader(null);
            }else sample=false;
        }
        int fill=dark?(sample?0x99505054:0xc9444447):(sample?0xbfffffff:0xe3e7e8eb);
        if(style==PRIMARY)fill=p.green;
        if(style==SELECTED)fill=(p.green&0xffffff)|0x36000000;
        if(style==SEGMENT)fill=dark?0x387f8085:0xcddfe0e5;
        paint.setColor(fill);c.drawRoundRect(face,radius,radius,paint);
        if(style!=SEGMENT){
            paint.setColor(Color.WHITE);
            paint.setShader(light);c.drawRoundRect(face,radius,radius,paint);
            paint.setShader(reflection);c.drawRoundRect(face,radius,radius,paint);
            paint.setStyle(Paint.Style.STROKE);paint.setStrokeWidth(Math.max(1,p.dp(1))*.9f);
            paint.setShader(rim);paint.setAlpha(style==SELECTED?90:210);c.drawRoundRect(face,radius,radius,paint);
            paint.setShader(null);
        }
        if(pressed){
            paint.setStyle(Paint.Style.FILL);paint.setColor(dark?0x33ffffff:0x18000000);
            c.drawRoundRect(face,radius,radius,paint);
        }
    }
    @Override public void getOutline(Outline out){out.setRoundRect(getBounds(),getBounds().height()/2f);}
    @Override public int getOpacity(){return PixelFormat.TRANSLUCENT;}
    @Override public void setAlpha(int a){}
    @Override public void setColorFilter(ColorFilter f){}

    /** Keep the selection on one layer while tab contents change. */
    static final class Tabs extends LinearLayout {
        private final Glass selection;
        private final Planner p;
        private float position=-1,start,end;
        private android.animation.ValueAnimator animator;
        Tabs(Planner p){super(p);this.p=p;selection=new Glass(p,SELECTED);setGravity(Gravity.CENTER_VERTICAL);}
        @Override protected void onLayout(boolean changed,int l,int t,int r,int b){
            super.onLayout(changed,l,t,r,b);
            View selected=null;
            for(int i=0;i<getChildCount();i++)if(getChildAt(i).isSelected())selected=getChildAt(i);
            if(selected==null){if(animator!=null)animator.cancel();position=-1;return;}
            float x=selected.getLeft()+selected.getWidth()*.5f;
            int w=selected.getWidth(),h=Math.min(selected.getHeight(),p.dp(36));
            selection.setBounds(0,0,w,h);
            if(position<0||changed||!android.animation.ValueAnimator.areAnimatorsEnabled()){
                if(animator!=null)animator.cancel();position=end=x;
            }else if(x!=end){
                if(animator!=null)animator.cancel();
                start=position;end=x;
                animator=android.animation.ValueAnimator.ofFloat(0,1);
                animator.setDuration(265);
                animator.addUpdateListener(a->{position=start+(end-start)*(float)a.getAnimatedValue();invalidate();});
                animator.start();
            }
        }
        @Override protected void dispatchDraw(Canvas c){
            if(position>=0){
                Rect bounds=selection.getBounds();
                c.save();c.translate(position,getHeight()*.5f);
                float wave=animator!=null&&animator.isRunning()?(float)Math.sin(Math.PI*animator.getAnimatedFraction()):0;
                c.scale(1+.24f*wave,1-.08f*wave);c.translate(-bounds.width()*.5f,-bounds.height()*.5f);
                selection.draw(c);c.restore();
            }
            super.dispatchDraw(c);
        }
    }

    /** Only sample the visible toolbar, never the full calendar or the toolbar itself. */
    static final class Layer extends LinearLayout {
        private final Planner p;
        final int step;
        final int[] origin=new int[2];
        private final Paint composite=new Paint(Paint.FILTER_BITMAP_FLAG);
        private Bitmap bitmap;
        private Canvas small;
        private int[] a,b;
        BitmapShader shader;
        boolean capturing,dirty=true;
        Layer(Planner p){
            super(p);this.p=p;step=Math.max(4,p.dp(4));setOrientation(VERTICAL);
            setBackground(new android.graphics.drawable.GradientDrawable(
                android.graphics.drawable.GradientDrawable.Orientation.TOP_BOTTOM,
                p.dark?new int[]{0xfa212122,0x98212122,0x75212122}:new int[]{0xfaf5f5f7,0x99f5f5f7,0x77f5f5f7}));
        }
        @Override protected void onSizeChanged(int w,int h,int oldW,int oldH){
            if(w<=0||h<=0)return;
            int cols=(w+step-1)/step,rows=(h+step-1)/step;
            bitmap=Bitmap.createBitmap(cols,rows,Bitmap.Config.ARGB_8888);
            small=new Canvas(bitmap);shader=new BitmapShader(bitmap,Shader.TileMode.CLAMP,Shader.TileMode.CLAMP);
            a=new int[cols*rows];b=new int[a.length];dirty=true;

        }
        void refresh(){dirty=true;invalidate();}
        @Override protected void dispatchDraw(Canvas c){
            if(dirty&&bitmap!=null){
                dirty=false;getLocationInWindow(origin);
                bitmap.eraseColor(p.dark?0xff212122:0xfff5f5f7);
                if(p.scroll.getScrollY()>0){
                    capturing=true;small.save();
                    try{
                        small.scale(1f/step,1f/step);
                        small.translate(p.body.getX(),p.body.getY()-p.scroll.getScrollY());p.body.draw(small);
                    }finally{small.restore();capturing=false;}
                    int w=bitmap.getWidth(),h=bitmap.getHeight();
                    bitmap.getPixels(a,0,w,0,0,w,h);
                    for(int n=0;n<2;n++){blur(a,b,w,h,1,w);blur(b,a,h,w,w,1);}
                    bitmap.setPixels(a,0,w,0,0,w,h);
                }
                p.nav.invalidate();
                for(int i=0;i<p.header.getChildCount();i++)p.header.getChildAt(i).invalidate();
            }
            if(bitmap!=null&&p.scroll.getScrollY()>0){
                c.save();c.scale(step,step);c.drawBitmap(bitmap,0,0,composite);c.restore();
                c.drawColor(p.dark?0xbd212122:0xbdf5f5f7);
            }
            super.dispatchDraw(c);
        }
        private void blur(int[] from,int[] to,int width,int height,int dx,int dy){
            for(int j=0;j<height;j++)for(int i=0;i<width;i++){
                int r=0,g=0,b=0;
                for(int d=-3;d<=3;d++){
                    int color=from[j*dy+Math.max(0,Math.min(width-1,i+d))*dx];
                    r+=Color.red(color);g+=Color.green(color);b+=Color.blue(color);
                }
                to[j*dy+i*dx]=Color.rgb(r/7,g/7,b/7);
            }
        }
    }
}
