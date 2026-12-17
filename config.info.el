streams_file=Αρχείο βάσης ροών,0
nginx_conf=Παραγόμενο αρχείο ρυθμίσεων του απομονωμένου RTMP nginx,0
nginx_main_conf=Παλιά ρύθμιση συμβατότητας· το module δεν γράφει πλέον στις ρυθμίσεις nginx του host,0
manage_nginx_include=Παλιά ρύθμιση συμβατότητας· τα includes στον nginx του host είναι πάντα απενεργοποιημένα,0
nginx_isolated=Ρύθμιση συμβατότητας· το restream τρέχει πάντα σε δικό του nginx,0
nginx_pid=PID file του απομονωμένου nginx,0
nginx_prefix=Φάκελος εργασίας (prefix) του απομονωμένου nginx,0
nginx_error_log=Αρχείο σφαλμάτων του απομονωμένου nginx,0
incoming_host=Προεπιλεγμένο δημόσιο hostname εισόδου για το OBS,0
listen_ipv6=Λήψη RTMP και μέσω IPv6 (1=ναι, 0=όχι),0
stunnel_conf=Παραγόμενο αρχείο ρυθμίσεων stunnel4,0
stunnel_service=Όνομα υπηρεσίας systemd του stunnel4,0
nginx_service=Παλιά ρύθμιση συμβατότητας· το nginx.service του host δεν επανεκκινείται ποτέ,0
local_rtmp_host=Τοπική διεύθυνση των tunnels RTMPS,0
local_rtmps_base_port=Πρώτη τοπική θύρα των tunnels RTMPS,0
application=Όνομα εφαρμογής RTMP εισόδου,0
nginx_unit=Όνομα υπηρεσίας systemd του απομονωμένου nginx,0
stat_port=Τοπική θύρα ζωντανών στατιστικών (μόνο localhost· 0 για απενεργοποίηση),0
icecast_dir=Φάκελος για ρυθμίσεις, κατάσταση και καταγραφή των προορισμών Icecast,0
ffmpeg_path=Διαδρομή του ffmpeg για τους προορισμούς Icecast (κενό = αναζήτηση στο PATH),0
worker_user=Χρήστης με τον οποίο τρέχουν οι workers και οι αποστολείς Icecast,0
icecast_tls_verify=Έλεγχος πιστοποιητικού TLS για τους servers icecasts:// (1=ναι, 0=όχι),0
deps_auto_install=Εγκατάσταση των εξαρτήσεων που λείπουν (RTMP module του nginx, ffmpeg, stunnel4) κατά την εγκατάσταση ή αναβάθμιση του module (1=ναι, 0=όχι),0
deps_disable_system_nginx=Απενεργοποίηση του nginx.service του συστήματος όταν το πακέτο nginx εγκαταστάθηκε από αυτό το module (1=ναι, 0=όχι),0
