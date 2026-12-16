package dev.muse.muse;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import java.io.*;

public final class WavePhoto {
    public interface Reply { void b(Object value); }
    private static final int REQUEST = 0x4d57;
    private static Reply pending;
    public static void pick(Activity host, Reply reply) {
        if(pending!=null){ reply.b(null);return; }
        Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        intent.addCategory(Intent.CATEGORY_OPENABLE);
        intent.setType("image/*");
        pending=reply;
        try { host.startActivityForResult(intent,REQUEST); }
        catch(RuntimeException e){pending=null;reply.b("error");}
    }
    public static boolean result(Activity host,int code,int status,Intent data) {
        if(code!=REQUEST)return false;
        final Reply reply=pending;
        pending=null;
        if(reply==null)return true;
        final Uri uri=data==null?null:data.getData();
        if(status!=Activity.RESULT_OK||uri==null){reply.b(null);return true;}
        if(!"content".equals(uri.getScheme())){reply.b("error");return true;}
        new Thread(()->{
            File temp=null;
            String answer="error";
            try {
                temp=File.createTempFile("wave-", ".img",host.getCacheDir());
                try(InputStream in=host.getContentResolver().openInputStream(uri);
                    OutputStream out=new FileOutputStream(temp)){
                    byte[] buf=new byte[32768];
                    int n,total=0;
                    while((n=in.read(buf))!=-1){
                        total+=n;
                        if(total>32*1024*1024)throw new IOException();
                        out.write(buf,0,n);
                    }
                }
                answer=temp.getAbsolutePath();
            } catch(Exception e){if(temp!=null)temp.delete();}
            final String result=answer;
            new Handler(Looper.getMainLooper()).post(()->reply.b(result));
        },"MusePhoto").start();
        return true;
    }
}
