# capgen.pl

v0.1a February 2026

## What is this?

*capgen.pl is very much a work in progress.*

`capgen.pl` is a static site generator for Gemini capsules, which also
generates an associated HTML site with the same content. It takes as input one
or more gemtext (`.gmi`) files, combines them with templates, substitutes
certain variables, and writes the output to new directories, one for Gemini,
and one for HTML. It also generates one or more Atom feeds that represent the
site content.

`capgen.pl` is written in Perl, and Perl expressions can be used in pages and
templates.

`capgen.pl` is highly opinionated about what a Gemini capsule should look like. In
particular, it thinks it should look like mine. That's not surprising, since this
is the tool I use to maintain my own Gemini capsule. A site consists of pages
divided into categories, with a specific "gemlog" category for marking
diary-type content. The significance of the "gemlog" category is its pages
result in a distinct Atom feed from the main site.

The utility is also opinionated about the source input structure. A `capgen.pl` project
should have the following directory structure:

~~~
config.pl
pages
  something.gmi
  something_else.gmi
templates
  category_footer.gmi
  category_header.gmi
  footer.gmi
  header.gmi
  category_footer.html
  category_header.html
  footer.html
  header.htm
assets
  gmi
    img
       image1.jpg
  html
    img
    css
      main.css
  shared
    img
~~~

All the template files are mandatory, but they may be empty.  You might want to
add others, as described below.  The quickest way to get this directory tree
set up is to copy the complete sample which gets installed at
`/usr/share/capgen/skeleton_site`. 

## Pre-requisites

`capgen.pl` is written in Perl, and needs a reasonably up-to-date Perl runtime.
It's only every been tested on Linux and, as it runs many standard Linux
utilities, it probably won't work anywhere else.

## Installation

    $ sudo ./install.sh

The installation creates `/usr/share/capgen/` and its various subdirectories, and
the file `/usr/bin/capgen.pl`, which is just a symlink to the executable in the
share directory.

## Running 

Just run 

    $ capgen.pl /path/to/site

With no path, the input path defaults to the current directory.

`capgen.pl` will first read `config.pl` in the input directory, and check
that it includes all the mandatory settings. It will then populate the output
directories, including building index files from the categories defined in
the gemtext source files.

## Input files

Inputs are any number of `.gmi` files in the `pages/` directory. These can be
plain gemtext, or can optionally include a metadata section, usually
at the top.

    ---
    title: my page
    categories: category1, category2...
    ...
    --- 

All the metadata is optional but, in practice, most input files will need some.

The metadata includes zero or more of the following entries.

`categories`: a comma-separate list of categories into which the page should be
placed. This can be empty, and probably will be for `index.gmi`.  For other files,
if there are no categories, you'll need to provide some other link to them, or
they'll be invisible. Category names should be human-readable, and may contain
spaces (spaces are replaced with `_` where they appear in filenames).

`title`: the page title, as displayed. If this is not given, `capgen.pl` looks
for the first top-level heading in the file. If there is no such heading, the
title defaults (rather uselessly) to the filename.

`published`: the publication data/time. `capgen.pl` uses the Perl `str2time`
function to parse the date, so it accepts a wide range of formats. I usually use
YYYY-MM-DD, because I don't care about the exact time.

If no `published` value is given, the publication date/time defaults to the
'updated' time, which is derived from the file timestamp.

`feeds`: a comma-separated list of feeds that this page will be added to, or
'none' if none.  If this entry is absent, the page is added to all feeds
defined. *This feature is only partly implemented at present.*

`header`: use an alternative header to the default. This should match a file
in `templates/`, but without an extension: '.html' or '.gmi' will be added as
appropriate. Of course, the relevant HTML or gemtext files must exist in
`templates/`.

`footer`: as for `header`. 

## Assets

During the build process, everything in the `assets/` directory tree gets copied
to the output directories. `assets/shared/` goes to both the Gemini and HTML
output. `assets/html/` only to HTML, and `assets/gmi/` only to the Gemini
output. The `assets/html/` tree can include a `css/` directory with a CSS
style-sheet that has been referenced in `header.html`.

## Configuration file

The main configuration file is `config.pl` in the top of the site directory
tree. The following entries are mandatory -- `capgen.pl` won't start without
them. 

`$gemini_base`: The base URL of the Gemini site to which the Gemini files will
be deployed. This is only used by the Atom feeds that `capgen.pl` writes, which
demand a full, not relative URL.

`$owner_name` and `$owner_email`: these also are inserted into Atom feeds.
Don't forget to escape the '@' in an email address to `\@`, Perl being Perl.

`$output_gemini` and `$output_html` are the output directories for Gemini and
HTML content. They should usually be given as full pathnames, so you can run
`capgen.pl` without being in the site directory (should you need to). For
example:

    $output_gemini = "${input_base}/_site_gemini";

`$site_title`: the main title for the site, as it should appear in captions
and Atom feeds.

## Substitution

All templates and generated pages are subject to Perl substitution. Anything
between a pair of `%%` markers is taken to be a Perl expression. `capgen.pl`
evaluates the expression, and replaces the markers. Any Perl expression
that returns a string value, or something that can be converted to one, can
be used. In practice, I use only a small number of variables and functions,
as described below.

For example, here is a way to include a link to the home page (in an HTML page)
on every page _except_ `index.html`:

    %%if ($file_being_generated =~ /index.html/) { return "" } else { return "<a href='index.html'>Home</a>";  } %%

## Variables

These can be substituted in pages and headers.

`$site_title`: the main site title, from `config.pl`.

`$page_title`: page title: see the "Metadata" section for where this comes
from.

`$timestamp_published`: publication time, as a Unix integer. You'll probably
want to covert this to something more readable.

`$timestamp_updated`: time of last update, also as a Unix integer.

Don't forget that Perl scalar variables have to start with a `$`.


## Functions

The following functions, specific to this implementation, might be useful in
pages and headings.

    %% make_category_list_index() %%
    %% make_category_list("my_category_name") %%

See the "Category indexes" section on how to use these.

Of course, ordinary Perl functions can also be used. For example:

    Published %% strftime('%Y-%m-%d', localtime ($timestamp_published)) %%


## Category indexes

`capgen.pl` scans all the categories in the source files, and generates indexes
with names `category_xxx.gmi`, where `xxx` is a sanitized version of the
category name. It's best not to create Gemtext files whose names start with
'category', as there could be a clash.

`capgen` doesn't generate an overall index of category indexes. However, any
page can show such an index by adding:

    %% make_category_list_index() %%

If you don't want to use the generated category index pages, you can just ignore them,
and create your own. Any page can get a list of posts that match a specific
category by including:

    %% make_category_list("my_category_name") %%

`capgen.pl` knows whether it's generating a Gemini page or an HTML page, and
will output the appropriate format.

## Gemlog

Any page whose category includes "gemlog" is taken to be part of the gemlog.
The only difference between these pages and any others is that a specific feed
is generated -- `gemlog.atom` -- for these pages. They can have categories, and
appear in index pages, just like other pages. `capgen.pl` makes the file
`category_gemlog.gmi` (and corresponding HTML) which any other page can link
to.

## Gotchas

`capgen.pl` really won't work well with source filenames whose names contain spaces,
or characters that have a particular meaning to Perl, like quotation marks. 

Error reporting within template substitutions is very poor. This is just a
consequence of the way Perl works, unfortunately.

Characters like `$` and `@` have a special meaning when used in Perl string
variables. To get the plain characters you'll need to write `\$` and `\@`.

This utility isn't intended to be a general-purpose HTML generator. It only
generates HTML because not everybody uses Gemini. The generated HTML looks like
a Gemini capsule, and there's no provision to control the layout or theme. You
can, of course, hack on the templates and the CSS files to get some control
over the appearance. Still, Gemini pages have a distinctive, retro look that
doesn't translate elegantly into HTML.

## Legal and author

`capgen.pl` is copyright (c)2026 Kevin Boone, released under the terms of the
GNU Public Licence v3.0. I'm publishing this source in accordance with
"IndieWeb" principles, that say: "Write what you need; document what you
write." This is the software I use to maintain my Gemini capsule and, to be
honest, I can't imagine it being much of much use to anyone else. But if it is,
so much the better.

