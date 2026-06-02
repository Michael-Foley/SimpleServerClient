# Purpose
This is a simple proof of concept for a client sending controller data to a server using UDP

# How to Build
> zig build
Must use zig version 0.16
The server exe is configured in build.zig to be for aarch64-linux-gnu. Change line 112 in build.zig to the desired arch. For the your native change the line to `.target = target`
The client exe is compiled for the native arch by default.

# Running the program
Server:
> ./server
Client:
> ./client <destination>
This destination could either be the IP address (port not included) or an alias that is configured in ~/.ssh/config

This was only tested with a wired controller so it may or may not work with a wireless controller
