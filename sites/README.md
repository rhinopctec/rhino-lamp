# Extra websites

`./rhino site add shop.example.com` makes a folder here for that website's files. Git ignores those folders, so updates never touch them. The main website is in `../www`.

Use `./rhino site remove` instead of deleting a folder by hand: it also removes the database and makes a backup first.
