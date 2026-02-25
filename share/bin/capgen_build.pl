#!/usr/bin/perl -w
#
# capgen.pl -- a static site generator for Gemini capsules
#
# Copyright (c)2026 Kevin Boone, GPLv3.0
#
use strict;
use File::Path qw( make_path );
use POSIX qw( strftime );
use Date::Parse;

## Global variables

## Please note that a lot of these variables are globals because they
##   get referred to during template substitution, which doesn't
##   happen in any particular function context. 

our $input_base = $ARGV[0]; ## Will adjust later in script
## The following template locations are worked out from the main
##   configuration file when the program starts
my $templates_dir;
my $template_gmi_header;
my $template_gmi_footer;
my $template_gmi_category_header;
my $template_gmi_category_footer;
my $template_html_header;
my $template_html_footer;
my $template_html_category_header;
my $template_html_category_footer;

## Site title, usually given in the configuration file.
our $site_title = "untitled";

## gemini_base is the base URL that will be used to fetch the
##   generated pages at runtime. It's only used in Atom feeds.
our $gemini_base;

## Also only used in Atom feeds
our $owner_name;
our $owner_email;

my $title; # Title of page currently being processed

# Timestamps of the page currentl being processed
my $timestamp_published = 0;
my $timestamp_updated = 0;
my $categories; # Reference to array of categories of the current page
my %page_metadata;

# all_categories is populated when the program scans all the input metadata
my @all_categories;

# The file currently being generated. This is used to work out whether 
#   we're currently generating a .gmi or .html file.
my $file_being_generated;

##
## sanitize_filename
## Remove spaces, etc.
##
sub sanitize_filename ($)
  {
  my $filename = $_[0];
  $filename =~ s/\s/_/g;
  return $filename;
  }

##
## format_categories_gemini
## Provided for page templates to add a category list
sub format_categories_gemini ($)
  {
  my $cats = $_[0];
  if ($cats)
    {
    my @acats = @$cats;
    my $gmi = "## Categories\n";
    foreach my $cat (@acats)
      {
      my $sanitized_cat = sanitize_filename ($cat);
      $gmi = "${gmi}=> category_$sanitized_cat.gmi $cat\n";
      }
    return $gmi;
    }
  else
    {
    return "";
    }
  }

##
## format_categories_html
## Called by page templates to add a category list for a specific category
sub format_categories_html ($)
  {
  my $cats = $_[0];
  if ($cats)
    {
    my @acats = @$cats;
    my $gmi = "<h2>Categories</h2>\n";
    foreach my $cat (@acats)
      {
      my $sanitized_cat = sanitize_filename ($cat);
      $gmi = "${gmi}<a href='category_$sanitized_cat.html'>$cat</a>\n";
      }
    return $gmi;
    }
  else
    {
    return "";
    }
  }

##
## make_category_list
## Used by templates, to generate a list of pages that match a 
##   specified category.
##
sub make_category_list ($)
  {
  my $cat = $_[0];
  if ($file_being_generated =~ /.gmi$/)
    {
    my $document = "";
    foreach my $key (sort{metadata_publ_compare ($a, $b)} keys %page_metadata)
      {
      if (page_metadata_has_category ($key, $cat))
	{
	my $metadata_ref = $page_metadata{$key};
	my %metadata = %$metadata_ref;
	my $title = $metadata{'title'};
	my $published = $metadata{'published'};
	my $published_str = strftime('%b %Y', localtime ($published));
	$document = "${document}=> $key.gmi $title ($published_str)\n";
	} 
      }
    return $document;
    }
  else
    {
    my $document = "";

    foreach my $key (sort{metadata_publ_compare ($a, $b)} keys %page_metadata)
      {
      if (page_metadata_has_category ($key, $cat))
	{
	my $metadata_ref = $page_metadata{$key};
	my %metadata = %$metadata_ref;
	my $title = $metadata{'title'};
	my $published = $metadata{'published'};
	my $published_str = strftime('%b %Y', localtime ($published));
	$document = "${document}<p><a href='$key.html'>$title</a> ($published_str)</p>\n";
	} 
      }
    return $document;
    }
  }

##
## make_category_list_index
## Used by templates, to generate a master list of categories
##
sub make_category_list_index ()
  {
  if ($file_being_generated =~ /.gmi$/)
    {
    my $document = "";
    foreach my $cat (sort{uc $a cmp uc $b} @all_categories)
      {
      my $sanitized_cat = sanitize_filename ($cat);
      $document = "${document}=> category_${sanitized_cat}.gmi $cat\n";
      }
    return $document;
    }
  else
    {
    my $document = "";

    foreach my $cat (sort{uc $a cmp uc $b} @all_categories)
      {
      my $sanitized_cat = sanitize_filename ($cat);
      $document = "${document}<p><a href='category_${sanitized_cat}.html'>$cat</a></p>\n";
      }

    return $document;
    }
  }

## 
## dump_page_metadata
## Used for debugging
##
sub dump_page_metadata ($)
  {
  my $page_basename = $_[0];
  my $page_hash = $page_metadata{$page_basename};
  if ($page_hash)
    {
    my $title = %$page_hash{'title'};
    print "title=$title\n";
    my $published = %$page_hash{'published'};
    print "published=$published\n";
    my $updated = %$page_hash{'updated'};
    print "updated=$updated\n";
    my $categories = %$page_hash{'categories'};
    if ($categories)
      {
      print "Categories: ";
      foreach my $cat (@$categories)
        {
        print "'$cat' ";
        }
      print "\n";
      }
    else
      {
      print "No categories\n";
      }
    }
  else
    {
    print ("No page metadata for $page_basename\n");
    }
  }

## 
## dump_all_page_metadata
## Used for debugging
##
sub dump_all_page_metadata ()
  {
  foreach my $key (keys %page_metadata)
    {
    printf ("$key\n---\n");
    dump_page_metadata ($key);
    print "\n";
    }
  }

##
## read_file
## Reads a whole file into a string
##
sub read_file ($)
  {
  my $file = $_[0];
  my $document = do 
    {
    local $/ = undef;
    open my $fh, "<", $file
        or die "could not open $file: $!";
    <$fh>;
    };
  return $document;
  }

##
## trim
## Remove white space from both ends of a string
##
sub trim { my $s = shift; $s =~ s/^\s+|\s+$//g; return "$s" };

##
## read_page_metadata
## Return a metadata hash for the input filename. This function
##   might return a null hash, or an empty hash, as well as
##   a hash with any number (including zero) of values set.
##
sub read_page_metadata ($)
  {
  my $page = $_[0];
  my %metadata;

  my @st = stat($page);
  $timestamp_updated = $st[9]; 
  $metadata{'updated'} = $timestamp_updated; 
  
  my $document = read_file ($page);

  $document =~ /\#([^\#]\s*.*)\n/;
  my $hash_title;
  if ($1) { $hash_title = trim ($1) };

  $document =~ /---\n(.*?)---\n/gmosx;
  my $meta_section = $1;

  my $metadata_title;
  my $metadata_feeds;

  if ($meta_section)
    {
    if ($meta_section =~ /title:\s*(.*)\n/)
      { $metadata_title = trim ($1) };

    if ($meta_section =~ /feeds:\s*(.*)\n/)
      { $metadata{'feeds'} = trim ($1) }; 

    if ($meta_section =~ /footer:\s*(.*)\n/)
      { $metadata{'footer'} = trim ($1) }; 

    if ($meta_section =~ /header:\s*(.*)\n/)
      { $metadata{'header'} = trim ($1) }; 

    if ($meta_section =~ /published:\s*(.*)\n/)
      { 
      $metadata{'published'} = str2time ($1);
      } 
    else
      { 
      print "Page $page has no publication date -- using file timestamp instead\n";
      $metadata{'published'} = $timestamp_updated; 
      } 
    
    if ($meta_section =~ /categories:\s*(.*)\n/)
      { 
      my @cats = split (',', $1);

      @cats = map { trim ($_) } @cats;

      @metadata{'categories'} = \@cats; 
      } 
    }
 
  if ($metadata_title)
    {
    $metadata{'title'} = $metadata_title; 
    }
  elsif ($hash_title)
    {
    $metadata{'title'} = $hash_title; 
    }
  else
    {
    $metadata{'title'} = $page; 
    }
  return %metadata;
  }

##
## general_substitutions
## We run this on every page and template, substituting the %%...%% blocks
##   for the results of evaluating their contents as Perl.
##
sub general_substitutions ($)
  {
  my $document = $_[0];
  $document =~ s/%%(.*?)%%/$1/eegmosx;
  return $document;
  }

##
## metadata_publ_compare
## Helper function to use with 'sort', for comparing the publication
##   dates in two metadata entries. The arguments are two page names. 
##
sub metadata_publ_compare ($$)
  {
  my $a = $_[0];
  my $b = $_[1];
  my $md_a_ref = $page_metadata{$a};
  my $md_b_ref = $page_metadata{$b};
  my $at = %$md_a_ref{'published'};
  my $bt = %$md_b_ref{'published'};
  return $bt cmp $at;
  }

##
## make_gmi_category_page
## Make a category_xxx page in the Gemini output directory, for a given
##   category name.
##
sub make_gmi_category_page ($$)
  {
  my $cat = $_[0];
  my $gmi_output_file = $_[1];

  my $header = read_file ($template_gmi_category_header); 
  $header = general_substitutions ($header);

  my $footer = read_file ($template_gmi_category_footer); 
  $footer = general_substitutions ($footer);

  my $document = "# $cat\n";

  foreach my $key (sort{metadata_publ_compare ($a, $b)} keys %page_metadata)
    {
    if (page_metadata_has_category ($key, $cat))
      {
      my $metadata_ref = $page_metadata{$key};
      my %metadata = %$metadata_ref;
      my $title = $metadata{'title'};
      my $published = $metadata{'published'};
      my $published_str = strftime('%b %Y', localtime ($published));
      $document = "${document}=> $key.gmi $title ($published_str)\n";
      } 
    }

  $document = "${document}\n";

  open my $OUT, '>', $gmi_output_file or die "can't open $gmi_output_file: $!";

  print $OUT $header;
  print $OUT $document;
  print $OUT $footer;
 
  close $OUT;
  }

##
## make_html_category_page
## Make a category_xxx page in the HTML output directory, for a given
##   category name.
##
sub make_html_category_page ($$)
  {
  my $cat = $_[0];
  my $html_output_file = $_[1];

  my $header = read_file ($template_html_category_header); 
  $header = general_substitutions ($header);

  my $footer = read_file ($template_html_category_footer); 
  $footer = general_substitutions ($footer);

  my $document = "<h1>$cat</h1>\n";

  foreach my $key (sort{metadata_publ_compare ($a, $b)} keys %page_metadata)
    {
    if (page_metadata_has_category ($key, $cat))
      {
      my $metadata_ref = $page_metadata{$key};
      my %metadata = %$metadata_ref;
      my $title = $metadata{'title'};
      my $published = $metadata{'published'};
      my $published_str = strftime('%b %Y', localtime ($published));
      $document = "${document}<p><a href='$key.html'>$title</a> ($published_str)</p>\n";
      } 
    }

  $document = "${document}\n";

  open my $OUT, '>', $html_output_file or die "can't open $html_output_file: $!";

  print $OUT $header;
  print $OUT $document;
  print $OUT $footer;
 
  close $OUT;
  }

##
## make_feed
#  Make an atom feed
##
sub make_feed ($$$)
  {
  my $category = $_[0]; # If empty, include all cats
  my $feed_base = $_[1];
  my $output_file = $_[2];
  open my $OUT, '>', $output_file or die "can't open $output_file: $!";

  print $OUT "<?xml version='1.0' encoding='utf-8'?>\n";
  print $OUT "<feed xmlns='http://www.w3.org/2005/Atom'>\n";

  print $OUT "  <id>$gemini_base</id>\n";
  if ($category)
    {
    print $OUT "  <title>$category : $site_title</title>\n";
    }
  else
    {
    print $OUT "  <title>$site_title</title>\n";
    }
  print $OUT "  <link rel='self' type='application/atom+xml' href='${gemini_base}${feed_base}'/>\n";

  my $updated = `date --rfc-3339=seconds`;
  chomp ($updated);
  $updated =~ s/\s/T/;

  print $OUT "  <author>\n";
  print $OUT "    <name>$owner_name</name>\n";
  print $OUT "    <email>$owner_email</email>\n";
  print $OUT "  </author>\n";

  foreach my $key (sort{metadata_publ_compare ($a, $b)} keys %page_metadata)
    {
    my $md_ref = $page_metadata{$key};
    my $title = %$md_ref{'title'};
    my $updated = %$md_ref{'updated'};
    my $published = %$md_ref{'published'};
    my $feeds = %$md_ref{'feeds'};
    my $categories_ref = %$md_ref{'categories'};
    my @categories;
    if ($categories_ref)
      {
      @categories = @$categories_ref;
      }
    my $include = 0;
    if ($feeds)
      {
      if ($feeds =~ /main/) { $include = 1; }
      }
    else
      {
      $include = 1;
      }
    if (@categories and ($category ne ""))
      {
      if (! grep (/^$category$/, @categories)) { $include = 0; }
      }

    if ($include)
      {
      my $updated_str = `date --rfc-3339=seconds -d \@$updated`;
      chomp ($updated_str);
      $updated_str =~ s/\s/T/;

      my $published_str = `date --rfc-3339=seconds -d \@$published`;
      chomp ($published_str);
      $published_str =~ s/\s/T/;

      print $OUT "  <entry>\n";
      my $url = "${gemini_base}${key}.gmi";
      print $OUT "     <id>$url</id>\n";
      print $OUT "     <title>$title</title>\n";
      print $OUT "     <updated>$updated_str</updated>\n";
      print $OUT "     <published>$published_str</published>\n";
      print $OUT "     <link type='text/gemini' href='$url'/>\n";
      print $OUT "  </entry>\n";
      }
    }

  print $OUT "</feed>\n";
  close $OUT;
  }

##
## page_metadata_has_category
## Returns true if the specific page metadata has has a category entry,
##   and the specific category is included.
##
sub page_metadata_has_category ($$)
  {
  my $page_name = $_[0];
  my $cat = $_[1];
  my $metadata_ref = $page_metadata{$page_name};
  if (!$metadata_ref) { return 0; }
  my %metadata = %$metadata_ref;
  my $categories_ref = $metadata{'categories'};
  if (!$categories_ref) { return 0; }
  my @categories = @$categories_ref;
  return (grep( /^$cat$/, @categories));
  }

##
## process_page_html
## Add headers and footers, substitute Perl expressions, and write an 
##   HTML output file. As part of this process, we have to transform
##   gemtext to HTML, which isn't all that difficult.
##
sub process_page_html ($$$)
  {
  my $input_file = $_[0];
  my $page_name = $_[1];
  my $html_output_file = $_[2];
  $file_being_generated = $html_output_file;
  print "Processing $input_file to $html_output_file\n";
 
  my $metadata_ref = $page_metadata{$page_name}; 
  my %metadata = %$metadata_ref;

  $title = $metadata{'title'};
  $categories = $metadata{'categories'};
  $timestamp_published = $metadata{'published'};
  $timestamp_updated = $metadata{'updated'}; 
  my $my_header = $metadata{'header'}; 
  my $my_footer = $metadata{'footer'}; 

  if ($my_header)
     {
     $my_header = "$input_base/templates/$my_header.html";
     }
  else
     {
     $my_header = $template_html_header;
     }

  if ($my_footer)
     {
     $my_footer = "$input_base/templates/$my_footer.html";
     }
  else
     {
     $my_footer = $template_html_footer;
     }

  open my $OUT, '>', $html_output_file or die "can't open $html_output_file: $!";

  my $header = read_file ($my_header); 
  $header = general_substitutions ($header);

  my $footer = read_file ($my_footer); 
  $footer = general_substitutions ($footer);

  my $document = read_file ($input_file);

  # Remove the metadata section
  $document =~ s/---.*?---\n//gmosx;

  my @lines = split ('\n', $document);
  $document = "";
  my $verbatim = 0;
  foreach my $line (@lines)
    {
    chomp $line;
    if ($verbatim)
      {
      if ($line =~ /^```/)
        {
        $verbatim = 0;
        $document = "${document}</pre>\n";
        }
      else
        {
        $document = "${document}${line}\n";
        }
      }
    else
      {
      if ($line =~ /^```/)
        {
        $verbatim = 1;
        $document = "${document}<pre class='codeblock'>\n";
        }
      else
        {
	$line =~ s/^\#\s(.*)/<h1>$1<\/h1>\n/;
	$line =~ s/^\#\#\s(.*)/<h2>$1<\/h2>\n/;
	$line =~ s/^\#\#\#\s(.*)/<h3>$1<\/h3>\n/;
        $line =~ s/^\*\s(.*)/<ul><li>$1<\/li><\/ul>\n/;
        $line =~ s/\b_(.*?)_\b/<i>$1<\/i>/g;
        $line =~ s/\b\*(.*?)\*\b/<b>$1<\/b>/g;
        $line =~ s/^>\s(.*)/<blockquote>$1<\/blockquote>\n/;
	$line =~ s/^=>\s(.*?).jpg\s(.*)/<figure><img src='$1.jpg'\/><figcaption>$2<\/figcaption><\/figure>\n/;
	$line =~ s/^=>\s(.*?).gif\s(.*)/<figure><img src='$1.gif'\/><figcaption>$2<\/figcaption><\/figure>\n/;
	$line =~ s/^=>\s(.*?).png\s(.*)/<figure><img src='$1.png'\/><figcaption>$2<\/figcaption><\/figure>\n/;
	$line =~ s/^=>\s(.*?).gmi\s(.*)/<a href='$1.html'>$2<\/a>\n/;
	$line =~ s/^=>\s(.*?)\s(.*)/<a href='$1'>$2<\/a>\n/;
	$line = "<p>$line</p>\n"; 
	$document = "${document}${line}\n";
        }
      }
    }

  # Substitute the basic stuff
  if (0)
    {
    #$document =~ s/^\#\s(.*?)\n/<h1>$1<\/h1>\n/gmosx;
    #$document =~ s/^\#\#\s(.*?)\n/<h2>$1<\/h2>\n/gmosx;
    #$document =~ s/^\#\#\#\s(.*?)\n/<h3>$1<\/h3>\n/gmosx;
    #$document =~ s/^\*\s(.*?)\n/<ul><li>$1<\/li><\/ul>\n/gmosx;
    $document =~ s/\*(.*?)\*/<b>$1<\/b>/gmosx;
    $document =~ s/\b_(.*?)_\b/<i>$1<\/i>/gmosx;
    #$document =~ s/^>\s(.*?)\n/<blockquote>$1<\/blockquote>\n/gmosx;
    #$document =~ s/^=>\s(.*?).png\s(.*?)\n/<figure><img src='$1.png'\/><figcaption>$2<\/figcaption><\/figure>\n/gmosx;
    ##$document =~ s/^=>\s(.*?).jpg\s(.*?)\n/<figure><img src='$1.jpg'\/><figcaption>$2<\/figcaption><\/figure>\n/gmosx;
    #$document =~ s/^=>\s(.*?).gif\s(.*?)\n/<figure><img src='$1.gif'\/><figcaption>$2<\/figcaption><\/figure>\n/gmosx;
    #$document =~ s/^=>\s(.*?).gmi\s(.*?)\n/<a href='$1.html'>$2<\/a>\n/gmosx;
    #$document =~ s/^=>\s(.*?)\s(.*?)\n/<a href='$1'>$2<\/a>\n/gmosx;
    #$document =~ s/^(.*?)\n/<p>$1<\/p>\n/gmosx;
    }

  print $OUT $header;
  $document = general_substitutions ($document);
  print $OUT $document;
  print $OUT $footer;
 
  close $OUT;
  }

##
## process_page_gmi
## Add headers and footers, substitute Perl expressions, and write a 
##   gemtext output file
##
sub process_page_gmi ($$$)
  {
  my $input_file = $_[0];
  my $page_name = $_[1];
  my $gmi_output_file = $_[2];
  $file_being_generated = $gmi_output_file;
  print "Processing $input_file to $gmi_output_file\n";
  
  my $metadata_ref = $page_metadata{$page_name}; 
  my %metadata = %$metadata_ref;

  $title=$metadata{'title'};
  $categories = $metadata{'categories'};
  $timestamp_published = $metadata{'published'};
  $timestamp_updated = $metadata{'updated'}; 
  my $my_header = $metadata{'header'}; 
  my $my_footer = $metadata{'footer'}; 

  if ($my_header)
     {
     $my_header = "$input_base/templates/$my_header.gmi";
     }
  else
     {
     $my_header = $template_gmi_header;
     }

  if ($my_footer)
     {
     $my_footer = "$input_base/templates/$my_footer.gmi";
     }
  else
     {
     $my_footer = $template_gmi_footer;
     }

  my $header = read_file ($my_header); 
  $header = general_substitutions ($header);

  my $footer = read_file ($my_footer); 
  $footer = general_substitutions ($footer);

  open my $OUT, '>', $gmi_output_file or die "can't open $gmi_output_file: $!";

  my $document = read_file ($input_file);

  # Remove the metadata section
  $document =~ s/---.*?---\n//gmosx;

  print $OUT $header;
  $document = general_substitutions ($document);
  print $OUT $document;
  print $OUT $footer;
 
  close $OUT;
  }

##
## process_page
## Process a single input page, generating Gemtext and HTML output pages
##
sub process_page ($$$$$)
  {
  my $input_file = $_[0];
  my $page_base = $_[1];
  my $page_name = $_[2];
  my $gmi_output_file = $_[3];
  my $html_output_file = $_[4];
  process_page_gmi ($input_file, $page_name, $gmi_output_file);
  process_page_html ($input_file, $page_name,  $html_output_file);
  }

##
### Start here

if (!$input_base)
  {
  $input_base = ".";
  }

my $main_config = "$input_base/config.pl";

our $output_gemini = "";
our $output_html = "";

print "Using config file $main_config\n";

require $main_config;

# Check the configuration; don't proceed if anything seems amiss.

if (!$output_gemini)
  {
  die "config.pl does not define output_gemini\n";
  }

if (!$output_html)
  {
  die "config.pl does not define output_html\n";
  }

if (!$gemini_base)
  {
  die "config.pl does not define gemini_base\n";
  }

if (!$owner_name)
  {
  die "config.pl does not define owner_name\n";
  }

if (!$owner_email)
  {
  die "config.pl does not define owner_email\n";
  }

if (! -d $output_gemini)
  {
  make_path ($output_gemini) or die "Can't create gemini output directory ${output_gemini}\n";
  }

if (! -d $output_html)
  {
  make_path ($output_html) or die "Can't create HTML output directory ${output_html}\n";
  }

my $pages_dir = "${input_base}/pages";

if (!-d $pages_dir)
  {
  make_path ($output_html) or die "Input directory has no pages/ directory\n";
  }

$templates_dir = "${input_base}/templates";

if (!-d $templates_dir)
  {
  die "Input directory has no templates/ directory\n";
  }

$template_gmi_header = "${input_base}/templates/header.gmi";

if (!-f $template_gmi_header)
  {
  die "Input directory has no templates/header.gmi file \n";
  }

$template_gmi_category_header = "${input_base}/templates/category_header.gmi";

if (!-f $template_gmi_category_header)
  {
  die "Input directory has no templates/category_header.gmi file \n";
  }

$template_gmi_footer = "${input_base}/templates/footer.gmi";

if (!-f $template_gmi_footer)
  {
  die "Input directory has no templates/footer.gmi file \n";
  }

$template_gmi_category_footer = "${input_base}/templates/category_footer.gmi";

if (!-f $template_gmi_category_footer)
  {
  die "Input directory has no templates/category_footer.gmi file \n";
  }

$template_html_header = "${input_base}/templates/header.html";

if (!-f $template_html_header)
  {
  die "Input directory has no templates/header.html file \n";
  }

$template_html_footer = "${input_base}/templates/footer.html";

if (!-f $template_html_footer)
  {
  die "Input directory has no templates/footer.html file \n";
  }

$template_html_category_footer = "${input_base}/templates/category_footer.html";

if (!-f $template_html_category_footer)
  {
  die "Input directory has no templates/category_footer.html file \n";
  }

$template_html_category_header = "${input_base}/templates/category_header.html";

if (!-f $template_html_category_footer)
  {
  die "Input directory has no templates/category_footer.html file \n";
  }

my $assets_html_dir = "${input_base}/assets/html";

if (!-d $assets_html_dir)
  {
  die "Input directory has no assets/html file \n";
  }

my $assets_gmi_dir = "${input_base}/assets/gmi";

if (!-d $assets_gmi_dir)
  {
  die "Input directory has no assets/gmi file \n";
  }

my $assets_shared_dir = "${input_base}/assets/shared";

if (!-d $assets_shared_dir)
  {
  die "Input directory has no assets/shared file \n";
  }

# Read the metadata, and build up the full category list

my @pages = glob ("$pages_dir/*.gmi");
foreach my $page (@pages)
  {
  my $page_base = `basename $page`;
  chomp $page_base;
  $page_base =~ /(.*)\.gmi/;
  my $page_name = $1; 
  my %meta = read_page_metadata ($page);
  $page_metadata{$page_name} = \%meta;
  my $categories_ref = $meta{'categories'}; 
  if ($categories_ref)
    {
    my @categories = @$categories_ref;
    foreach my $cat (@categories)
      {
      if ( !grep( /^$cat$/, @all_categories) ) 
        {
        push (@all_categories, $cat);
        }
      }
    }
  }


## Transform each page

foreach my $page (@pages)
  {
  my $page_base = `basename $page`;
  chomp $page_base;
  $page_base =~ /(.*)\.gmi/;
  my $page_name = $1; 
  my $gmi_output_page = "${output_gemini}/$page_base";
  my $html_output_page = "${output_html}/$page_base";
  $html_output_page =~ s/\.gmi/\.html/;
  process_page ($page, $page_base, $page_name, $gmi_output_page, $html_output_page); 
  }

## Make category index pages

foreach my $cat (@all_categories)
  {
  my $sanitized_category = sanitize_filename ($cat);
  my $gmi_output_page = "${output_gemini}/category_${sanitized_category}.gmi";
  my $html_output_page = "${output_html}/category_${sanitized_category}.html";

  make_gmi_category_page ($cat, $gmi_output_page);
  make_html_category_page ($cat, $html_output_page);
  }

# Make the Atom feeds

make_feed ("", "feed.atom", "$output_gemini/feed.atom");
make_feed ("gemlog", "gemlog.atom", "$output_gemini/gemlog.atom");

# Copy assets to the output directory

system ("cp -pru $assets_shared_dir/* $output_html/ 2> /dev/null");
system ("cp -pru $assets_shared_dir/* $output_gemini/ 2> /dev/null");
system ("cp -pru $assets_html_dir/* $output_html/ 2> /dev/null");
system ("cp -pru $assets_gmi_dir/* $output_gemini/ 2> /dev/null");
system ("cp -pru $output_gemini/*.atom $output_html/");


