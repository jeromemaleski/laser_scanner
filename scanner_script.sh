#!bin/bash

# --- Configuration ---
PI_HOSTS=("pi_1" "pi_2" "pi_3") # Hostnames or IP addresses of your Raspberry Pis
PI_USER="ubuntu" # Username on the Raspberry Pis
CPP_SAVE_SCRIPT_PATH="~/cpp_save" # Path to the cpp_save script on each Pi
RAMDISK_PATH_ON_PI="/mnt/ramdisk" # Path to the ramdisk on each Pi

# This array will store the PIDs of the cpp_save scripts on each Pi
declare -A CPP_SAVE_PIDS

# --- Helper Functions ---
log_message() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') - $1"
}

start_cpp_save_on_pi() {
    local pi_host=$1
    log_message "Starting cpp_save on $pi_host..."
    # Start cpp_save in the background and try to get its PID
    # Using nohup to ensure it keeps running even if ssh session has issues
    # Redirecting output to /dev/null unless cpp_save needs to log elsewhere
    local pid
    pid=$(ssh "${PI_USER}@${pi_host}" "nohup ${CPP_SAVE_SCRIPT_PATH} >/dev/null 2>&1 & echo \$!")
    
    if [[ -n "$pid" && "$pid" -eq "$pid" ]] 2>/dev/null; then # Check if pid is a number
        CPP_SAVE_PIDS["$pi_host"]=$pid
        log_message "cpp_save started on $pi_host with PID: ${pid}"
    else
        log_message "ERROR: Failed to start or get PID for cpp_save on $pi_host. Response: $pid"
        log_message "Attempting to find by process name as a fallback (less reliable)."
        # This is a fallback and less precise. Assumes cpp_save has a unique process name.
    fi
}

stop_cpp_save_on_pi() {
    local pi_host=$1
    local pid=${CPP_SAVE_PIDS["$pi_host"]}

    if [[ -n "$pid" ]]; then
        log_message "Stopping cpp_save on $pi_host (PID: $pid)..."
        ssh "${PI_USER}@${pi_host}" "kill $pid"
        # Add a small delay to allow the process to terminate
        sleep 2
        # Check if it's still running
        if ssh "${PI_USER}@${pi_host}" "ps -p $pid > /dev/null"; then
            log_message "WARNING: cpp_save (PID: $pid) on $pi_host may not have terminated. Sending SIGKILL."
            ssh "${PI_USER}@${pi_host}" "kill -9 $pid"
        else
            log_message "cpp_save (PID: $pid) on $pi_host stopped."
        fi
        unset CPP_SAVE_PIDS["$pi_host"] # Clear the stored PID
    else
        log_message "No specific PID for cpp_save on $pi_host. Attempting to stop by process name (pkill)..."
        # Fallback: attempt to kill by script name. This is broader.
        # Be cautious if other scripts might match this pattern.
        ssh "${PI_USER}@${pi_host}" "pkill -f ${CPP_SAVE_SCRIPT_PATH}"
        log_message "Sent pkill command for ${CPP_SAVE_SCRIPT_PATH} on $pi_host."
    fi
}

copy_data_from_pi() {
    local pi_host=$1
    local source_path_on_pi=$2
    local local_dest_path=$3

    log_message "Copying data from $pi_host:$source_path_on_pi to $local_dest_path ..."
    mkdir -p "$local_dest_path"
    if scp -r "${PI_USER}@${pi_host}:${source_path_on_pi}/"* "$local_dest_path/"; then
        log_message "Data successfully copied from $pi_host."
    else
        log_message "ERROR: Failed to copy data from $pi_host."
    fi
}

delete_ramdisk_contents_on_pi() {
    local pi_host=$1
    local ramdisk_path=$2
    log_message "Deleting contents of ramdisk ($ramdisk_path) on $pi_host..."
    # Using 'rm -rf path/*' is safer than 'rm -rf path' if path is a symlink or mount point
    ssh "${PI_USER}@${pi_host}" "rm -rf ${ramdisk_path}/*"
    log_message "Ramdisk contents deleted on $pi_host."
}

# --- Main Script ---

# Step 1: Get experiment name and initial append [cite: 1]
log_message "Script started."
read -p "Enter experiment name: " EXPERIMENT_NAME
if [[ -z "$EXPERIMENT_NAME" ]]; then
    log_message "ERROR: Experiment name cannot be empty. Exiting."
    exit 1
fi

# Step 2: Create a base directory for local save files [cite: 1]
LOCAL_BASE_SAVE_DIR="./${EXPERIMENT_NAME}" # All data for this experiment goes here
mkdir -p "$LOCAL_BASE_SAVE_DIR"
if [ $? -ne 0 ]; then
    log_message "ERROR: Could not create base directory $LOCAL_BASE_SAVE_DIR. Exiting."
    exit 1
fi
log_message "Local base save directory created at $LOCAL_BASE_SAVE_DIR"

CURRENT_APPEND="" # Initialize

while true; do
    # Part of Step 1 (for subsequent runs) and Step 8 [cite: 1]
    if [[ -z "$CURRENT_APPEND" ]]; then # First iteration
        read -p "Enter append (this will be appended to the directory name for each measurement): " CURRENT_APPEND
    else
        log_message "Measurement has been saved to ${FULL_MEASUREMENT_DIR}"
        read -p "Please enter the next append name or press [n] to exit: " NEXT_APPEND
        if [[ "$NEXT_APPEND" == "n" || "$NEXT_APPEND" == "N" ]]; then
            break # Exit the main loop
        fi
        CURRENT_APPEND="$NEXT_APPEND"
    fi

    if [[ -z "$CURRENT_APPEND" ]]; then
        log_message "ERROR: Append name cannot be empty. Please try again."
        continue # Ask for append again
    fi
    
    FULL_MEASUREMENT_DIR="${LOCAL_BASE_SAVE_DIR}/${EXPERIMENT_NAME}_${CURRENT_APPEND}"

    # Step 4: Run cpp_save script on each Pi [cite: 1]
    # (Step 3 is implicit in SSH commands)
    log_message "Starting measurement cycle with append: $CURRENT_APPEND"
    for pi_hostname in "${PI_HOSTS[@]}"; do
        start_cpp_save_on_pi "$pi_hostname"
    done

    # Step 5: Tell user to start measurement and wait for Enter to stop [cite: 1]
    log_message "All cpp_save scripts started (or attempted)."
    read -p "Measurement scripts are running on Raspberry Pis. You can now start your measurement. Press [ENTER] to stop and save data."

    # When user hits enter, stop cpp_save on all Pis
    log_message "User pressed [ENTER]. Stopping cpp_save scripts..."
    for pi_hostname in "${PI_HOSTS[@]}"; do
        stop_cpp_save_on_pi "$pi_hostname"
    done
    log_message "All cpp_save scripts stopped (or stop command sent)."

    # Step 6: Inform user, create directories, and copy data [cite: 1]
    log_message "Data is being copied..."
    
    for pi_hostname in "${PI_HOSTS[@]}"; do
        # Create local directory for this Pi's data: [Experiment Name]/[Experiment Name_Append Name]/[pi name]
        PI_SPECIFIC_LOCAL_DIR="${FULL_MEASUREMENT_DIR}/${pi_hostname}"
        mkdir -p "$PI_SPECIFIC_LOCAL_DIR"
        if [ $? -ne 0 ]; then
            log_message "ERROR: Could not create directory $PI_SPECIFIC_LOCAL_DIR. Skipping copy for this Pi."
            continue
        fi
        copy_data_from_pi "$pi_hostname" "$RAMDISK_PATH_ON_PI" "$PI_SPECIFIC_LOCAL_DIR"
    done

    # Step 7: Delete contents of the ramdisk on each Pi [cite: 1]
    log_message "Deleting ramdisk contents on all Pis..."
    for pi_hostname in "${PI_HOSTS[@]}"; do
        delete_ramdisk_contents_on_pi "$pi_hostname" "$RAMDISK_PATH_ON_PI"
    done
    
    # Step 8 is handled at the beginning of the loop for the next iteration or exit
done

# Step 9: If user enters [n], print message and exit [cite: 1]
log_message "Experiment '$EXPERIMENT_NAME' complete. Exiting script."
exit 0