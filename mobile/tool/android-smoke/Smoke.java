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
  for(int i=0;i<70;i++){SystemClock.sleep(400);refresh();if(find(label)!=null)return find(label);}
  String extra="";
  for(String msg:new String[]{"Could not","Incorrect","expired","unavailable","Offline","No apps","Waiting for","Server error","many requests"})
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
   Bundle args=new Bundle();
   args.putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE,value);
   if(!n.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT,args))throw new AssertionError("fill failed");
   SystemClock.sleep(400);return;
  }
  throw new AssertionError("missing input");
 }
 public void onStart(){
  Bundle result=new Bundle();
  try{
   ui=getUiAutomation();
   startActivitySync(new Intent().setClassName(pkg,pkg+".MainActivity").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
   if(!fields.containsKey("restore")){
    waitFor("Your PC screen time");
    fill(0,fields.getString("email"));fill(1,fields.getString("password"));
    click(waitFor("Sign in"));
   }
   waitFor("PC SCREEN TIME");
   waitFor("1h 01m 01s");
   waitFor("App time breakdown");
   waitFor("Microsoft Edge");
   waitFor("ChatGPT");
   click(waitFor("Reminders"));
   waitFor("Daily limits");
   click(waitFor("Profile"));
   waitFor("Account server");
   if(fields.containsKey("restore")){click(waitFor("Sign out"));waitFor("Sign in");}
   result.putString("status","PASS synced report, reminders and profile");
   finish(Activity.RESULT_OK,result);
  }catch(Throwable e){result.putString("status",e.toString());finish(Activity.RESULT_CANCELED,result);}
 }
}
