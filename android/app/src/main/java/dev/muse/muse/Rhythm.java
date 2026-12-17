package dev.muse.muse;
import android.media.AudioTrack;
import java.nio.ByteBuffer;
import java.lang.ref.WeakReference;

// Read only bytes accepted by the sink. Store envelopes, never audio.
public final class Rhythm {
    private static volatile Rhythm current;
    final WeakReference<AudioTrack> owner;
    final int channels, format, step, block;
    final float alpha;
    final long[] frames=new long[512];
    final int[] levels=new int[512];
    volatile long cursor;
    long written;
    int n;
    float low,sub,prev,bs,energy,treble,avgB=.04f,avgE=.06f,avgH=.02f,attack;
    Rhythm(AudioTrack track) {
        owner=new WeakReference<>(track);
        channels=track.getChannelCount();
        format=track.getAudioFormat();
        step=channels*(format==4?4:2);
        block=Math.max(1,track.getSampleRate()/100);
        alpha=1f-(float)Math.exp(-2*Math.PI*155/track.getSampleRate());
    }
    public static int write(AudioTrack track,ByteBuffer buf,int count,int mode){
        int pos=buf.position();
        int bytes=track.write(buf,count,mode);
        if(bytes>0) try{
            Rhythm r=current;
            if(r==null||r.owner.get()!=track){ current=r=new Rhythm(track); Output.attach(track); }
            if(r.step>0&&(r.format==2||r.format==4)) r.consume(buf,pos,pos+bytes);
        }catch(RuntimeException ignored){}
        return bytes;
    }
    public static void flush(AudioTrack track){
        track.flush();
        Rhythm r=current;
        if(r!=null&&r.owner.get()==track)current=null;
    }
    static int byteLevel(float x){return Math.max(0,Math.min(255,(int)(255*x)));}
    void consume(ByteBuffer buf,int pos,int end){
        for(;pos+step<=end;pos+=step){
            float x;
            if(format==2){
                int s=(buf.get(pos)&255)+(buf.get(pos+1)<<8);
                if(channels>1)s=(s+(buf.get(pos+2)&255)+(buf.get(pos+3)<<8))/2;
                x=s/32768f;
            }else{
                x=buf.getFloat(pos);
                if(channels>1)x=(x+buf.getFloat(pos+4))*.5f;
                if(!(x>=-2&&x<=2))x=0;
            }
            low+=alpha*(x-low);
            sub+=alpha*(low-sub);
            bs+=sub*sub;
            energy+=x*x;
            treble+=(x-prev)*(x-prev);
            prev=x;
            written++;
            if(++n<block)continue;
            float b=(float)Math.sqrt(bs/n),e=(float)Math.sqrt(energy/n),h=(float)Math.sqrt(treble/n);
            float onset=Math.max((b-avgB*1.25f)/(.045f+avgB),(h-avgH*1.45f)/(.023f+avgH));
            attack=Math.max(attack*.855f,Math.min(1,onset));
            avgB+=(b-avgB)*.044f; avgE+=(e-avgE)*.019f; avgH+=(h-avgH)*.055f;
            int idx=(int)(cursor&511);
            levels[idx]=byteLevel(b/(.075f+1.15f*avgB))|(byteLevel(e/(.11f+avgE))<<8)|(byteLevel(attack)<<16);
            frames[idx]=written;
            cursor++;
            n=0;bs=energy=treble=0;
        }
    }
    public static int read(){
        Rhythm r=current;
        if(r==null)return 0;
        AudioTrack track=r.owner.get();
        if(track==null)return 0;
        try{
            long head=track.getPlaybackHeadPosition()&0xffffffffL;
            long last=r.cursor;
            for(long i=last-1;i>=Math.max(0,last-512);i--){
                int idx=(int)(i&511);
                if(r.frames[idx]<=head+r.block)return r.levels[idx];
            }
        }catch(RuntimeException ignored){}
        return 0;
    }
}
