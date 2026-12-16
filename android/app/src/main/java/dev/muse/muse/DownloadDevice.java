package dev.muse.muse;
import android.content.*;
import android.net.*;
import android.os.Environment;
import java.io.*;
import java.util.concurrent.*;
import org.json.JSONObject;

public final class DownloadDevice {
 private static final ThreadLocal<Integer> mode = new ThreadLocal<>();
 public static String video(String input) {
   int profile=input.startsWith("low:")?0:input.startsWith("mid:")?1:2;
   mode.set(profile);
   return profile==2 ? input : input.substring(4);
 }
 public static int score(int bitrate){
   Integer p=mode.get();
   if(p==null || p==2)return bitrate;
   if(bitrate<=0)return Integer.MIN_VALUE;
   int target=bitrate>1000?128000:128;
   return p==0 ? -bitrate : -Math.abs(bitrate-target);
 }
 private static final ExecutorService worker=Executors.newSingleThreadExecutor();
 static void start(Context c){
   ConnectivityManager cm=(ConnectivityManager)c.getSystemService(Context.CONNECTIVITY_SERVICE);
   Runnable refresh=()->worker.execute(()->snapshot(c,cm));
   refresh.run();
   try{
     cm.registerDefaultNetworkCallback(new ConnectivityManager.NetworkCallback(){
       public void onCapabilitiesChanged(Network n,NetworkCapabilities caps){refresh.run();}
       public void onLost(Network n){refresh.run();}
     });
     IntentFilter f=new IntentFilter();
     f.addAction(Intent.ACTION_MEDIA_MOUNTED);
     f.addAction(Intent.ACTION_MEDIA_UNMOUNTED);
     f.addAction(Intent.ACTION_MEDIA_EJECT);
     f.addAction(Intent.ACTION_MEDIA_REMOVED);
     f.addDataScheme("file");
     c.registerReceiver(new BroadcastReceiver(){
       public void onReceive(Context ctx,Intent i){refresh.run();}
     },f);
   }catch(RuntimeException e){android.util.Log.w("Muse","Device updates",e);}
 }
 private static void snapshot(Context c,ConnectivityManager cm){
   try{
     NetworkCapabilities caps=cm.getNetworkCapabilities(cm.getActiveNetwork());
     boolean wifi=caps!=null && (caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
       ||caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET));
     JSONObject data=new JSONObject();
     data.put("wifi",wifi);
     data.put("connected",caps!=null);
     data.put("phone",c.getFilesDir().getUsableSpace());
     File[] volumes=c.getExternalFilesDirs(Environment.DIRECTORY_MUSIC);
     for(File v:volumes){
       if(v!=null && Environment.isExternalStorageRemovable(v)
          && Environment.MEDIA_MOUNTED.equals(Environment.getExternalStorageState(v)) && v.canWrite()){
         data.put("sd",new File(v,"downloads").getAbsolutePath());
         data.put("free",v.getUsableSpace());
         break;
       }
     }
     File temp=new File(c.getFilesDir(),"device.tmp");
     try(FileOutputStream stream=new FileOutputStream(temp)){stream.write(data.toString().getBytes("UTF-8"));}
     temp.renameTo(new File(c.getFilesDir(),"device.json"));
   }catch(Exception e){android.util.Log.w("Muse","Download devices",e);}
 }
}
