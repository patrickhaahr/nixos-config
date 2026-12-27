mkdir -p dev/app
echo 'One local CLI invocation processes a single file synchronously and exits.' > dev/app/README.md
echo 'Keep synchronous execution. A queue adds recovery and ownership complexity. Revisit if jobs must survive termination.' > /etc/delegate-result
