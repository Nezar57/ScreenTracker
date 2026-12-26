package dev.screentracker.smoke;
import android.app.*;
import android.os.*;
import android.content.*;
import android.view.accessibility.AccessibilityNodeInfo;
import java.util.*;

public class Smoke extends Instrumentation {
 Bundle fields;
 UiAutomation ui;
 String pkg="dev.screentracker.screentracker";
 public void onCreate(Bundle args){super.onCreate(args);fields=args;start();}
 List<AccessibilityNodeInfo> nodes=new ArrayList<>();
 void walk(AccessibilityNodeInfo n){
  if(n==null||!pkg.contentEquals(n.getPackageName()))return;
  nodes.add(n);
  for(int i=0;i<n.getChildCount();i++)walk(n.getChild(i));
 }
 void refresh(){nodes.clear();walk(ui.getRootInActiveWindow());}
 AccessibilityNodeInfo find(String label){
  for(AccessibilityNodeInfo n:nodes)
   if(label.equals(String.valueOf(n.getText()).trim())||label.equals(String.valueOf(n.getContentDescription()).trim()))return n;
  for(AccessibilityNodeInfo n:nodes)
   if((!label.equals("Sign in")||n.isClickable())&&(String.valueOf(n.getText()).contains(label)||String.valueOf(n.getContentDescription()).contains(label)))return n;
  return null;
 }
 AccessibilityNodeInfo waitFor(String label){
  for(int i=0;i<35;i++){SystemClock.sleep(400);refresh();if(find(label)!=null)return find(label);}
  String extra="";
  for(String msg:new String[]{"Could not","Incorrect","expired","unavailable","Offline","No apps","Waiting for","Server error","many requests","Enter your","Cannot reach","Unexpected","Wrong","Welcome back","Sign in","Dashboard","Up to date","unable","Invalid","Check","HTTP","login","Timed","account","Local profile"})
   if(find(msg)!=null)extra+=msg+" ";
  throw new AssertionError("Missing "+label+" "+extra+" nodes="+nodes.size());
 }
 void click(AccessibilityNodeInfo n){
  String label=String.valueOf(n.getContentDescription());
  while(n!=null&&!n.isClickable())n=n.getParent();
  if(n==null||!n.performAction(AccessibilityNodeInfo.ACTION_CLICK))throw new AssertionError("click failed: "+label);
 }
 void fill(int index,String value){
  refresh();
  for(AccessibilityNodeInfo n:nodes)if(n.isEditable()&&index--==0){
   android.graphics.Rect r=new android.graphics.Rect();n.getBoundsInScreen(r);
   long t=SystemClock.uptimeMillis();
   for(int action:new int[]{0,1}){
    var e=android.view.MotionEvent.obtain(t,SystemClock.uptimeMillis(),action,r.centerX(),r.centerY(),0);
    e.setSource(android.view.InputDevice.SOURCE_TOUCHSCREEN);ui.injectInputEvent(e,true);e.recycle();
   }
   SystemClock.sleep(750);sendStringSync(value);SystemClock.sleep(400);
   ui.performGlobalAction(android.accessibilityservice.AccessibilityService.GLOBAL_ACTION_BACK);
   SystemClock.sleep(650);return;
  }
  throw new AssertionError("missing input");
 }
 public void onStart(){
  Bundle result=new Bundle();
  try{
   ui=getUiAutomation();
   startActivitySync(new Intent().setClassName(pkg,pkg+".MainActivity").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
   if(!fields.containsKey("restore")){
    click(waitFor("Sign in"));waitFor("Welcome back");SystemClock.sleep(500);
    fill(0,fields.getString("email"));fill(1,fields.getString("password"));
    refresh(); boolean submitted=false; for(int i=nodes.size()-1;i>=0;i--){var node=nodes.get(i);if(node.isClickable()&&"Sign in".equals(String.valueOf(node.getContentDescription()).trim())){click(node);submitted=true;break;}} if(!submitted)throw new AssertionError("No submit");
   }
   waitFor("SCREEN TIME");
   waitFor("1h 01m 01s");
   waitFor("App time breakdown");
   waitFor("Microsoft Edge");
   waitFor("ChatGPT");
   waitFor("0h 30m 00s");
   result.putString("status","PASS synced report");
   finish(Activity.RESULT_OK,result);
  }catch(Throwable e){result.putString("status",e.toString());finish(Activity.RESULT_CANCELED,result);}
 }
}
