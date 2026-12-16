package dev.muse.muse;

import android.app.*;
import android.appwidget.*;
import android.content.*;
import android.database.Cursor;
import android.graphics.*;
import android.net.Uri;
import android.os.*;
import android.widget.RemoteViews;
import java.io.*;
import java.util.concurrent.*;

public class Deck extends AppWidgetProvider {
public static class W0 extends Deck {}
public static class W1 extends Deck {}
public static class W2 extends Deck {}
public static class W3 extends Deck {}
public static class W4 extends Deck {}
public static class W5 extends Deck {}
public static class W6 extends Deck {}
public static class W7 extends Deck {}
public static class W8 extends Deck {}
public static class W9 extends Deck {}
public static class W10 extends Deck {}
public static class W11 extends Deck {}
public static class W12 extends Deck {}
public static class W13 extends Deck {}
public static class W14 extends Deck {}
private static final String[] KEYS = {"p","pn","p","p","lp","pn","bpn","bpn","bpn","pn","bpnl","pn","p","sbpnr","lbpnr"};
 private static final ExecutorService io=Executors.newSingleThreadExecutor();
 private static FileObserver observer;
 private static volatile boolean ready;
 private static File folder(Context c){
   File d=new File(c.getFilesDir(),"deck");
   d.mkdirs();
   return d;
 }
 private static int res(Context c,String type,String name){
   return c.getResources().getIdentifier(name,type,c.getPackageName());
 }
 private static int[] ids(Context c,int i){
   return AppWidgetManager.getInstance(c).getAppWidgetIds(
      new ComponentName(c,Deck.class.getName()+"$W"+i));
 }
 private static void paint(Context c,int i,int[] ids){
   if(ids.length==0)return;
   RemoteViews v=new RemoteViews(c.getPackageName(),res(c,"layout","deck"+i));
   File f=new File(folder(c),"frame"+i+".png");
   int record=res(c,"id","record");
   Bitmap image=f.exists()? BitmapFactory.decodeFile(f.getPath()):null;
   if(image!=null)v.setImageViewBitmap(record,image);
   int flags=PendingIntent.FLAG_IMMUTABLE|PendingIntent.FLAG_UPDATE_CURRENT;
   Intent open=c.getPackageManager().getLaunchIntentForPackage(c.getPackageName());
   if(open!=null)v.setOnClickPendingIntent(record,PendingIntent.getActivity(c,110,open,flags));
   for(char key:KEYS[i].toCharArray()){
      Intent cmd=new Intent(c,Tap.class).setAction("muse.deck."+key)
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK|Intent.FLAG_ACTIVITY_NO_ANIMATION|Intent.FLAG_ACTIVITY_EXCLUDE_FROM_RECENTS);
      v.setOnClickPendingIntent(res(c,"id","tap"+key),PendingIntent.getActivity(c,200+key,cmd,flags));
   }
   AppWidgetManager.getInstance(c).updateAppWidget(ids,v);
 }
 private static void sync(Context c){
   StringBuilder list=new StringBuilder();
   for(int i=0;i<KEYS.length;i++){
     if(ids(c,i).length>0)list.append(i).append(",");
   }
   File dir=folder(c),tmp=new File(dir,"active.tmp");
   try{
     try(FileOutputStream s=new FileOutputStream(tmp)){s.write(list.toString().getBytes("UTF-8"));}
     tmp.renameTo(new File(dir,"active"));
   }catch(IOException e){android.util.Log.w("Muse","Widget list",e);}
 }
 @Override public void onUpdate(Context c,AppWidgetManager m,int[] widgets){
   int i=Integer.parseInt(getClass().getSimpleName().substring(1));
   paint(c,i,widgets);sync(c);
 }
 @Override public void onDeleted(Context c,int[] widgets){sync(c);}
 @Override public void onDisabled(Context c){sync(c);}
 public static class Boot extends ContentProvider {
   @Override public boolean onCreate(){
     final Context c=getContext().getApplicationContext();
     observer=new FileObserver(folder(c).getPath(),FileObserver.MOVED_TO|FileObserver.CLOSE_WRITE){
       @Override public void onEvent(int event,String name){
         if("ready".equals(name)){ready=true;return;}
         if(name==null||!name.matches("frame[0-9]{1,2}\\.png"))return;
         final int i=Integer.parseInt(name.substring(5,name.length()-4));
         if(i<KEYS.length)io.execute(()->paint(c,i,ids(c,i)));
       }
     };
     observer.startWatching();
     DownloadDevice.start(c);
     io.execute(()->sync(c));
     return true;
   }
   public String getType(Uri u){return null;}
   public Cursor query(Uri u,String[] p,String w,String[] a,String o){return null;}
   public Uri insert(Uri u,ContentValues v){return null;}
   public int update(Uri u,ContentValues v,String w,String[] a){return 0;}
   public int delete(Uri u,String w,String[] a){return 0;}
 }
 public static class Tap extends Activity {
   @Override public void onCreate(Bundle state){
     super.onCreate(state);
     try{
       String a=getIntent().getAction();
       if(a==null||!a.matches("muse[.]deck[.]([pbnlsr])"))return;
       File command=new File(folder(this),"cmd"+System.nanoTime()+a.charAt(a.length()-1));
       command.createNewFile();
       if(!ready){
         Intent launch=getPackageManager().getLaunchIntentForPackage(getPackageName());
         if(launch!=null)startActivity(launch);
       }
     }catch(IOException e){android.util.Log.w("Muse","Widget command",e);}
     finally{finish();}
   }
 }
}
