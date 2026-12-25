<?php
function sendJson($url,$body,$headers){
 $c=curl_init($url);
 curl_setopt_array($c,[CURLOPT_POST=>true,CURLOPT_POSTFIELDS=>$body,CURLOPT_HTTPHEADER=>$headers,CURLOPT_TIMEOUT=>5,CURLOPT_RETURNTRANSFER=>true]);
 $out=curl_exec($c);
 if(curl_getinfo($c,CURLINFO_HTTP_CODE)!==200)throw new RuntimeException();
 return json_decode($out,true);
}
function notifyGoal($uid,$day){
 if(queryDb('SELECT 1 FROM alerts WHERE uid=? AND day=?',$uid,$day)->fetchColumn())return;
 $targets=queryDb('SELECT push_id FROM sessions WHERE uid=? AND expires>UTC_TIMESTAMP() AND push_id IS NOT NULL',$uid)->fetchAll(PDO::FETCH_COLUMN);
 if(!$targets)return;
 $goal=queryDb('SELECT goal FROM users WHERE id=?',$uid)->fetchColumn();
 if(queryDb('SELECT SUM(seconds) FROM activity WHERE uid=? AND day=? AND app NOT LIKE ":%"',$uid,$day)->fetchColumn()<$goal)return;
 $config=json_decode(file_get_contents(getenv('ST_FIREBASE')),true);
 $encode=fn($raw)=>rtrim(strtr(base64_encode($raw),'+/','-_'),'=');
 $url='https://oauth2.googleapis.com/token';
 $jwt=$encode(json_encode(['alg'=>'RS256','typ'=>'JWT'])).'.'.$encode(json_encode(['iss'=>$config['client_email'],'aud'=>$url,'iat'=>time(),'exp'=>time()+3600,'scope'=>'https://www.googleapis.com/auth/firebase.messaging']));
 if(!openssl_sign($jwt,$signature,$config['private_key'],OPENSSL_ALGO_SHA256))throw new RuntimeException();
 $access=sendJson($url,http_build_query(['grant_type'=>'urn:ietf:params:oauth:grant-type:jwt-bearer','assertion'=>$jwt.'.'.$encode($signature)]),[])['access_token'];
 if(!queryDb('INSERT IGNORE INTO alerts VALUES(?,?)',$uid,$day)->rowCount())return;
 $sent=false;
 foreach($targets as $target){
 try{sendJson('https://fcm.googleapis.com/v1/projects/'.$config['project_id'].'/messages:send',json_encode(['message'=>['token'=>$target,'notification'=>['title'=>'ScreenTracker','body'=>'You reached your daily PC screen time goal.']]]),['Content-Type: application/json','Authorization: Bearer '.$access]);$sent=true;}
 catch(Throwable $e){error_log('ScreenTracker FCM delivery failed');}
 }
 if(!$sent)queryDb('DELETE FROM alerts WHERE uid=? AND day=?',$uid,$day);
}
